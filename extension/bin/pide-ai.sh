#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=../../scripts/common.sh disable=SC1091
source "$SCRIPT_DIR/../../scripts/common.sh"
# shellcheck source=../../scripts/pide-ai-common.sh disable=SC1091
source "$SCRIPT_DIR/../../scripts/pide-ai-common.sh"

{ read -r requested_root; read -r consumed; } < <(parse_project_root_option "$@")
shift "$consumed"
[[ $# -eq 0 ]] || die "usage: pide-ai.sh [--project-root DIR]"
resolve_project "$requested_root"
[[ "${PROJECT_CONF[isabelle_version]}" == Isabelle2026 ]] ||
  die "PIDE AI requires isabelle_version=Isabelle2026 in $PROJECT_DESCRIPTOR."
require_isabelle2026
# pide_ai_ready refuses any PIDE AI component from outside the pin, a second
# Tool_Extensions included. The server serves the core tools without
# Tool_Extensions, so their absence, as before setup is rerun after a tooling
# update, only warns; doctor fails. The pinned ones without their JAR stop the
# launcher, as the core does.
pide_ai_ready
if ! pide_ai_extensions_ready; then
  echo "WARNING: $PIDE_AI_EXTENSIONS_ABSENT The server starts without the sledgehammer and build_document tools." >&2
fi
pide_ai_max_memory
home_user="$("$ISABELLE_CMD" getenv -b ISABELLE_HOME_USER)" ||
  die "Cannot read ISABELLE_HOME_USER from Isabelle2026."
preferences="$(pide_ai_preferences "$home_user")"
[[ "$(pide_ai_disk_preference "$preferences")" == false ]] ||
  die "$preferences does not set $PIDE_AI_DISK_OPTION = false, so sessions that
agents start with start_session would save Isabelle symbols as Unicode glyphs,
which Isabelle's batch build rejects. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh
while no Isabelle2026 jEdit runs: jEdit rewrites that file when it exits."

cd "$PROJECT_CHECKOUT_ROOT"
# The -o option reaches only the session the server starts itself; the
# preference above covers the sessions that the start_session tool starts.
server=("$ISABELLE_CMD" pide_mcp -d "$PROJECT_FORMAL_ROOT" -R "${PROJECT_CONF[build_session]}"
  -o pide_ai_unicode_symbols_disk=false)

# Each exec below replaces this process, so the server keeps its pid, its
# stdio (the MCP transport), the signals sent to it and its exit status.
if [[ "$PIDE_AI_MAX_MEMORY_MB" == none ]]; then
  echo "WARNING: the PIDE AI server runs without a memory cap ($PIDE_AI_MAX_MEMORY_ORIGIN is none)." >&2
  exec "${server[@]}"
fi

pide_ai_settings
ml_max_heap_mb="$(pide_ai_ml_max_heap_mb "$PIDE_AI_MAX_MEMORY_MB" \
  "$(pide_ai_setting ISABELLE_TOOL_JAVA_OPTIONS || true)")"
pide_ai_limit_ml_heap "$ml_max_heap_mb"

if [[ "$(uname -s)" == Darwin ]]; then
  # No cgroups: each prover keeps its heap limit and the JVM its -Xmx, but
  # nothing bounds their sum. Not validated on a macOS host.
  echo "WARNING: macOS cannot cap the PIDE AI server as a whole; each prover's heap is limited to ${ml_max_heap_mb}M and the JVM to its -Xmx." >&2
  exec env -i "${PIDE_AI_SETTINGS[@]}" "${server[@]}"
fi

pide_ai_scope_check ||
  die "Cannot cap the PIDE AI server's memory: $PIDE_AI_SCOPE_ERROR.
The server runs in a systemd user scope (systemd-run --user), which needs a
systemd user session and its D-Bus (XDG_RUNTIME_DIR or DBUS_SESSION_BUS_ADDRESS
in the environment). To start it without a cap, set $PIDE_AI_MAX_MEMORY_VARIABLE=none."

# One scope per server: MemoryMax covers the JVM and every session's prover.
# A runaway proof meets its prover's heap limit first and fails in that
# session alone. Only several large provers together reach the cap; the kernel
# then kills the largest process, often the JVM, and OOMPolicy=stop ends the
# rest, since a prover outlives its JVM while it still has work. In scope mode
# systemd-run runs the server itself, in its own environment.
unit="pide-ai-$(sanitize_name "$(basename "$PROJECT_CHECKOUT_ROOT")")-$$.scope"
systemd_run="$(command -v systemd-run)"
scope=(--user --scope --collect --unit="$unit"
  -p MemoryMax="${PIDE_AI_MAX_MEMORY_MB}M" -p MemorySwapMax=0 -p OOMPolicy=stop)
# systemd 254 warns that a later release expands $VAR in the command by default.
[[ "$("$systemd_run" --help 2>/dev/null)" != *--expand-environment* ]] ||
  scope+=(--expand-environment=no)
echo "PIDE AI memory cap: $PIDE_AI_MAX_MEMORY ($PIDE_AI_MAX_MEMORY_ORIGIN), Poly/ML heap limit ${ml_max_heap_mb}M per prover" >&2
exec env -i "${PIDE_AI_SETTINGS[@]}" "$systemd_run" "${scope[@]}" -- "${server[@]}"
