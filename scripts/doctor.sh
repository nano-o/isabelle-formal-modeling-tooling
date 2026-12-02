#!/usr/bin/env bash
set -uo pipefail

# shellcheck source=common.sh disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/common.sh"
# shellcheck source=pide-ai-common.sh disable=SC1091
source "$TOOLING_ROOT/scripts/pide-ai-common.sh"

# Doctor only reads: no bytecode caches, no index refreshes, no scratch files.
export PYTHONDONTWRITEBYTECODE=1 GIT_OPTIONAL_LOCKS=0
TOKEN_FILE="${IQ_TOKEN_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/isabelle-iq/auth-token}"
ALLOW_DIRTY=false
requested_root=""
failures=0
notes=0

usage() {
  cat <<'EOF'
Usage: doctor.sh [--project-root DIR] [--allow-dirty]

Check the project's descriptor and project files, the tooling clone, the host
Isabelle and agent configuration, and the prover tooling for the project's
release. Prints remediation commands without running them or writing files.

  --project-root DIR  Checkout to diagnose (default: nearest descriptor above $PWD)
  --allow-dirty       Pass with a modified tooling clone or submodule, or skills
                      in link mode, marking the report
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project-root) [[ -n "${2:-}" ]] || die "--project-root requires an argument"; requested_root="$2"; shift 2 ;;
    --project-root=*) requested_root="${1#--project-root=}"; shift ;;
    --allow-dirty) ALLOW_DIRTY=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

ok() { printf '[OK]   %s\n' "$*"; }
note() { printf '[NOTE] %s\n' "$*"; notes=$((notes + 1)); }
problem() { printf '[FAIL] %s\n' "$*"; failures=$((failures + 1)); }
file_mode() { stat -c '%a' "$1" 2>/dev/null; }

echo "Isabelle tooling doctor ($TOOLING_ROOT)"

# --- project descriptor -------------------------------------------------------

descriptor_ok=false
if resolve_error="$( (resolve_project "$requested_root") 2>&1 >/dev/null)"; then
  resolve_project "$requested_root"
  descriptor_ok=true
  ok "Project descriptor: $PROJECT_DESCRIPTOR"
  ok "A ${PROJECT_CONF[model_kind]:-code} project; source root $PROJECT_SOURCE_ROOT; formal root $PROJECT_FORMAL_ROOT"
  session_dir="$PROJECT_FORMAL_ROOT/${PROJECT_CONF[session_dir]}"
  if [[ ! -f "$PROJECT_FORMAL_ROOT/ROOT" && ! -f "$PROJECT_FORMAL_ROOT/ROOTS" ]]; then
    problem "Formal root has no ROOT or ROOTS: $PROJECT_FORMAL_ROOT"
  elif [[ ! -d "$session_dir" ]]; then
    problem "session_dir does not exist: $session_dir"
  elif [[ "${PROJECT_CONF[isabelle_version]}" == Isabelle2026 ]]; then
    ok "PIDE AI session ${PROJECT_CONF[build_session]} in $session_dir"
  else
    ok "Session ${PROJECT_CONF[build_session]} in $session_dir (ic2 base ${PROJECT_CONF[ic2_base_session]})"
  fi
else
  problem "${resolve_error#ERROR: }"
fi
expected_isabelle="${PROJECT_CONF[isabelle_version]:-Isabelle2025-2}"
use_pide_ai=false
find_project_executable=find_isabelle
isabelle_env=ISABELLE_TOOLING_ISABELLE
# find_isabelle tries PATH first, so its variable cannot override a wrong release there.
wrong_release_hint="Put the bin/ of $expected_isabelle first on PATH; $isabelle_env is read only when no isabelle is on PATH."
if [[ "$expected_isabelle" == Isabelle2026 ]]; then
  use_pide_ai=true
  find_project_executable=find_isabelle2026
  isabelle_env=ISABELLE_TOOLING_ISABELLE2026
  wrong_release_hint="Set $isabelle_env to its installation directory or executable."
fi

# --- ISABELLE_TOOLING_ROOT ------------------------------------------------------------
#
# The project's .mcp.json, .codex/config.toml and worker profiles name the
# tooling only through this variable.

if [[ -z "${ISABELLE_TOOLING_ROOT:-}" ]]; then
  problem "ISABELLE_TOOLING_ROOT is not set; the project's agent tools need it. Set it in your shell profile: export ISABELLE_TOOLING_ROOT=$TOOLING_ROOT, then restart the host session."
elif [[ "$(canonical_dir "$ISABELLE_TOOLING_ROOT" 2>/dev/null)" != "$TOOLING_ROOT" ]]; then
  problem "ISABELLE_TOOLING_ROOT names $ISABELLE_TOOLING_ROOT, but this doctor runs from $TOOLING_ROOT; point it at the runtime checkout, or run that checkout's doctor."
else
  ok "ISABELLE_TOOLING_ROOT names this tooling checkout"
fi

# --- Isabelle -----------------------------------------------------------------------

isabelle_version=""
isabelle_home_user=""
if ISABELLE_CMD="$("$find_project_executable")"; then
  isabelle_version="$("$ISABELLE_CMD" version 2>/dev/null || true)"
  if [[ "$isabelle_version" == "$expected_isabelle" ]]; then
    ok "$expected_isabelle: $ISABELLE_CMD"
    isabelle_home_user="$("$ISABELLE_CMD" getenv -b ISABELLE_HOME_USER 2>/dev/null || true)"
  else
    problem "Expected $expected_isabelle, found ${isabelle_version:-unusable} at $ISABELLE_CMD. $wrong_release_hint"
  fi
else
  problem "Isabelle not found. Install $expected_isabelle from https://isabelle.in.tum.de, then put its bin/ on PATH or set $isabelle_env."
fi

# --- tooling clone and AutoCorrode submodule ------------------------------------------

autocorrode_rev=""
if [[ "$use_pide_ai" == false ]]; then
  recorded_rev="$(git -C "$TOOLING_ROOT" ls-files --stage -- AutoCorrode 2>/dev/null | awk '$1 == "160000" {print $2; exit}')"
  if [[ -z "$recorded_rev" ]]; then
    problem "AutoCorrode is not recorded as a submodule of the tooling clone."
  elif [[ ! -f "$AUTOCORRODE_DIR/iq/iq_bridge.py" ]]; then
    problem "AutoCorrode is not populated; run: git -C $TOOLING_ROOT submodule update --init"
  else
    autocorrode_rev="$(git -C "$AUTOCORRODE_DIR" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$autocorrode_rev" == "$recorded_rev" ]]; then
      ok "AutoCorrode submodule matches the recorded revision: $autocorrode_rev"
    else
      problem "AutoCorrode HEAD (${autocorrode_rev:-unknown}) does not match the recorded gitlink ($recorded_rev); run: git -C $TOOLING_ROOT submodule update"
    fi
  fi
fi

tooling_head="$(git -C "$TOOLING_ROOT" rev-parse HEAD 2>/dev/null || true)"
if [[ "$use_pide_ai" == true ]]; then
  dirty="$(git -C "$TOOLING_ROOT" --no-optional-locks status --porcelain --ignore-submodules=all 2>/dev/null)"
else
  dirty="$(git -C "$TOOLING_ROOT" --no-optional-locks status --porcelain --ignore-submodules=none 2>/dev/null; git -C "$AUTOCORRODE_DIR" --no-optional-locks status --porcelain 2>/dev/null | sed 's|^|AutoCorrode/|')"
fi
if [[ -n "$dirty" ]]; then
  if [[ "$ALLOW_DIRTY" == true ]]; then
    note "Tooling clone or submodule is modified (--allow-dirty): $(printf '%s' "$dirty" | awk '{print $2}' | paste -sd' ')"
  else
    problem "Tooling clone or submodule is modified; scripts execute while HEAD still matches. Commit, or pass --allow-dirty: $(printf '%s' "$dirty" | awk '{print $2}' | paste -sd' ')"
  fi
else
  ok "Tooling clone is clean at $tooling_head"
fi
# --- project files ----------------------------------------------------------------------
#
# sync --check compares the skills, worker profiles, MCP declarations and the
# instruction block with the pinned Git object, and the runtime checkout with
# the pin: the one-active-runtime rule.

# relay PREFIX: pass [OK]/[NOTE]/[FAIL] lines from stdin through ok/note/problem.
relay() {
  local prefix="$1" line
  while IFS= read -r line; do
    case "$line" in
      "[OK]"*) ok "$prefix${line#"[OK]   "}" ;;
      "[NOTE]"*) note "$prefix${line#"[NOTE] "}" ;;
      "[FAIL]"*) problem "$prefix${line#"[FAIL] "}" ;;
      *) [[ -z "$line" ]] || problem "$prefix$line" ;;
    esac
  done
}

if [[ "$descriptor_ok" == true ]]; then
  check_args=(sync --check --project-root "$PROJECT_CHECKOUT_ROOT")
  [[ "$ALLOW_DIRTY" == true ]] && check_args+=(--allow-dirty)
  relay "Project files: " < <("$TOOLING_ROOT/bin/isabelle-tooling" "${check_args[@]}" 2>&1)
fi

# --- host configuration ------------------------------------------------------------------
#
# The project's files are the only delivery: an installed Isabelle plugin or
# its marketplace, a user-level iq server or a user-level proof-worker profile
# would duplicate them. CLAUDE_CONFIG_DIR and CODEX_HOME isolate fixtures.

relay "Host configuration: " < <(python3 - "${PROJECT_CHECKOUT_ROOT:-}" "$use_pide_ai" <<'PYEOF'
import json, os, sys, tomllib
from pathlib import Path
home = Path.home()
claude = Path(os.environ['CLAUDE_CONFIG_DIR']) if os.environ.get('CLAUDE_CONFIG_DIR') else home / '.claude'
claude_json = claude / '.claude.json' if os.environ.get('CLAUDE_CONFIG_DIR') else home / '.claude.json'
codex = Path(os.environ.get('CODEX_HOME') or home / '.codex')
project = sys.argv[1]
pide_ai = sys.argv[2] == 'true'
server = 'isabelle-pide-mcp' if pide_ai else 'iq'
found = []


def load_json(path):
    try:
        return json.loads(path.read_text()) if path.is_file() else {}
    except (OSError, ValueError):
        print(f'[NOTE] cannot read {path}; its contents were not checked')
        return {}


def keys(data, *path):
    for key in path:
        data = data.get(key, {}) if isinstance(data, dict) else {}
    return list(data) if isinstance(data, dict) else []


plugin = lambda k: k.startswith('isabelle-formal-modeling@')
market = lambda k: k.startswith('isabelle-formal-modeling')
installed = load_json(claude / 'plugins/installed_plugins.json')
settings = load_json(claude / 'settings.json')
for key in sorted(set(keys(installed, 'plugins') + keys(settings, 'enabledPlugins'))):
    if plugin(key):
        found.append(f'Claude Code has the plugin {key} ({claude}); uninstall it: claude plugin uninstall {key}')
for key in sorted(set(keys(load_json(claude / 'plugins/known_marketplaces.json')) +
                      keys(settings, 'extraKnownMarketplaces'))):
    if market(key):
        found.append(f'Claude Code knows the marketplace {key} ({claude}); remove it: '
                     f'claude plugin marketplace remove {key}')
user = load_json(claude_json)
if server in keys(user, 'mcpServers'):
    found.append(f'Claude Code declares a user-level {server} MCP server in {claude_json}; remove it: '
                 f'claude mcp remove --scope user {server}')
if project and server in keys(user, 'projects', project, 'mcpServers'):
    found.append(f'Claude Code declares a local {server} MCP server for {project} in {claude_json}; remove it: '
                 f'claude mcp remove --scope local {server}')
config = codex / 'config.toml'
try:
    codex_config = tomllib.loads(config.read_text()) if config.is_file() else {}
except (OSError, tomllib.TOMLDecodeError):
    print(f'[NOTE] cannot read {config}; its contents were not checked')
    codex_config = {}
for key in keys(codex_config, 'plugins'):
    if plugin(key):
        found.append(f'Codex CLI has the plugin {key} in {config}; uninstall it and remove its [plugins] table')
for key in keys(codex_config, 'marketplaces'):
    if market(key):
        found.append(f'Codex CLI knows the marketplace {key} in {config}; remove its [marketplaces] table')
if server in keys(codex_config, 'mcp_servers'):
    found.append(f'Codex CLI declares a user-level {server} MCP server in {config}; remove [mcp_servers.{server}] there')
for path in sorted((claude / 'agents').glob('*.md')) if not pide_ai else []:
    if path.stem == 'ic2-prover' or '\nname: ic2-prover\n' in path.read_text(errors='replace'):
        found.append(f'a user-level Claude Code proof-worker profile duplicates the project one: move {path} aside')
for path in sorted((codex / 'agents').glob('*.toml')) if not pide_ai else []:
    if path.stem == 'ic2_prover' or '\nname = "ic2_prover"' in '\n' + path.read_text(errors='replace'):
        found.append(f'a user-level Codex CLI proof-worker profile duplicates the project one: move {path} aside')
for message in found:
    print(f'[FAIL] {message}')
if not found:
    print(f'[OK]   no Isabelle plugin, marketplace, user-level {server} server'
          + ('' if pide_ai else ' or proof-worker profile') + f' ({claude}, {codex})')
PYEOF
)

if [[ "$use_pide_ai" == true && "$isabelle_version" == Isabelle2026 ]]; then
  if pide_report="$(pide_ai_ready 2>&1)"; then
    ok "PIDE AI $PIDE_AI_REVISION is registered and built."
    # Without them the launcher still starts the server, with a warning.
    if pide_report="$(pide_ai_extensions_ready 2>&1)"; then
      ok "PIDE AI Tool_Extensions (sledgehammer, build_document) are registered and built."
    else
      pide_report="${pide_report#ERROR: }"
      problem "${pide_report:-$PIDE_AI_EXTENSIONS_ABSENT}"
    fi
  else
    problem "${pide_report#ERROR: }"
  fi

  # Symbols on disk: the launcher refuses to start without the preference.
  if [[ -n "$isabelle_home_user" ]]; then
    preferences="$(pide_ai_preferences "$isabelle_home_user")"
    if [[ "$(pide_ai_disk_preference "$preferences")" == false ]]; then
      ok "PIDE AI sessions save Isabelle symbols as ASCII escapes ($PIDE_AI_DISK_OPTION = false in $preferences)"
    else
      problem "$preferences does not set $PIDE_AI_DISK_OPTION = false, so the PIDE AI launcher refuses to start. Close any Isabelle2026 jEdit (it rewrites that file when it exits), then run $TOOLING_ROOT/scripts/setup-pide-ai.sh"
    fi
    # A tool filter hides tools from every server, whatever setup registered.
    # The defaults, include "*" and exclude "", filter nothing.
    mapfile -t tool_filters < <(
      sed -nE 's/^[[:space:]]*(pide_ai_tools_(include|exclude)[[:space:]]*=.*[^[:space:]])[[:space:]]*$/\1/p' \
        "$preferences" 2>/dev/null |
        grep -vxE 'pide_ai_tools_include[[:space:]]*=[[:space:]]*("\*"|\*)|pide_ai_tools_exclude[[:space:]]*=[[:space:]]*""' || true)
    for tool_filter in "${tool_filters[@]}"; do
      note "$preferences sets $tool_filter, so PIDE AI servers leave out the tools it filters, whatever setup registered"
    done
  fi

  # The server's memory cap, as the launcher applies it.
  if cap_error="$( (pide_ai_max_memory) 2>&1 >/dev/null)"; then
    pide_ai_max_memory
    if [[ "$PIDE_AI_MAX_MEMORY_MB" == none ]]; then
      note "The PIDE AI server starts without a memory cap ($PIDE_AI_MAX_MEMORY_ORIGIN is none)"
    elif ! ml_heap="$(pide_ai_ml_max_heap_mb "$PIDE_AI_MAX_MEMORY_MB" \
        "$("$ISABELLE_CMD" getenv -b ISABELLE_TOOL_JAVA_OPTIONS 2>/dev/null)" 2>&1)"; then
      problem "${ml_heap#ERROR: }"
    elif [[ "$(uname -s)" == Darwin ]]; then
      note "macOS cannot cap the PIDE AI server as a whole; each prover's heap is limited to ${ml_heap}M"
    elif pide_ai_scope_check; then
      ok "The PIDE AI server runs in a systemd user scope capped at $PIDE_AI_MAX_MEMORY ($PIDE_AI_MAX_MEMORY_ORIGIN), each prover's heap limited to ${ml_heap}M"
    else
      problem "The PIDE AI launcher refuses to start: it cannot cap the server's memory ($PIDE_AI_SCOPE_ERROR). It needs a systemd user session; $PIDE_AI_MAX_MEMORY_VARIABLE=none starts the server without a cap."
    fi
  else
    problem "${cap_error#ERROR: }"
  fi

  # Raw glyphs in the project's sources: the batch build does not read them
  # as Isabelle symbols. Glyphs are the code points of Isabelle's symbol table.
  if [[ "$descriptor_ok" == true ]]; then
    symbol_tables="$("$ISABELLE_CMD" getenv -b ISABELLE_SYMBOLS 2>/dev/null || true)"
    relay "" < <(python3 - "$PROJECT_FORMAL_ROOT" "$symbol_tables" "$ISABELLE_CMD" <<'PYEOF'
import os, re, shlex, sys
root, tables, isabelle = sys.argv[1], sys.argv[2], sys.argv[3]
glyphs = set()
for table in filter(None, tables.split(':')):
    try:
        text = open(table, encoding='utf-8').read()
    except OSError:
        continue
    for match in re.finditer(r'^\\<\^?[A-Za-z0-9_\']+>\s+code:\s*0x([0-9a-fA-F]+)', text, re.M):
        glyphs.add(chr(int(match.group(1), 16)))
if not glyphs:
    print("[NOTE] Cannot read Isabelle2026's symbol table; theory sources were not checked for raw symbols")
    sys.exit()
found = []
for directory, subdirectories, files in os.walk(root):
    subdirectories[:] = sorted(d for d in subdirectories if not d.startswith('.'))
    for name in sorted(files):
        if not name.endswith(('.thy', '.ML', '.sml', '.sig')):
            continue
        path = os.path.join(directory, name)
        try:
            lines = open(path, encoding='utf-8', errors='replace').read().splitlines()
        except OSError:
            continue
        hits = [(number, ''.join(sorted(set(line) & glyphs))) for number, line in enumerate(lines, 1)
                if not glyphs.isdisjoint(line)]
        if hits:
            found.append((path, hits))
if not found:
    print(f'[OK]   No raw Isabelle symbols (Unicode glyphs) in the theory sources under {root}')
else:
    shown = ', '.join(f'{os.path.relpath(path, root)}:{hits[0][0]} ({hits[0][1]}, {len(hits)} line(s))'
                      for path, hits in found[:10])
    more = f' and {len(found) - 10} more' if len(found) > 10 else ''
    command = ' '.join(shlex.quote(arg) for arg in [isabelle, 'symbols'] + [path for path, _ in found])
    print(f'[FAIL] {len(found)} theory source(s) under {root} hold raw Isabelle symbols (Unicode glyphs), '
          f"which Isabelle's batch build does not read as symbols: {shown}{more}. "
          f'Encode them as ASCII escapes, after saving or unloading them in any editor or PIDE session: {command}')
PYEOF
)
  fi
fi

# --- ic2 component -----------------------------------------------------------------

if [[ "$use_pide_ai" == false ]]; then
if [[ -n "$isabelle_home_user" ]]; then
  mapfile -t ic2_components < <("$ISABELLE_CMD" components -l 2>/dev/null | awk '/^  \//{print $1}' | grep -E '/ic2$' || true)
  expected_component="$IC2_COMPONENT_DIR"
  if [[ "${#ic2_components[@]}" -eq 0 ]]; then
    problem "No ic2 component is registered; run: $TOOLING_ROOT/scripts/build-ic2.sh (isabelle components -u $expected_component)"
  elif [[ "${#ic2_components[@]}" -gt 1 ]]; then
    problem "${#ic2_components[@]} ic2 components are registered (Isabelle would load whichever comes first): ${ic2_components[*]}. Keep only $expected_component; remove others with: isabelle components -x DIR"
  elif [[ "$(canonical_dir "${ic2_components[0]}" 2>/dev/null)" != "$expected_component" ]]; then
    problem "The registered ic2 component is ${ic2_components[0]}, not the tooling clone's. Move it: isabelle components -x ${ic2_components[0]} && isabelle components -u $expected_component"
  elif [[ ! -f "$expected_component/lib/ic2.jar" ]]; then
    problem "The ic2 JAR is not built; run: $TOOLING_ROOT/scripts/build-ic2.sh"
  elif [[ -n "$autocorrode_rev" && "$expected_component/lib/ic2.jar" -ot "$expected_component/etc/build.props" ]]; then
    problem "The ic2 JAR predates the component sources; rebuild: $TOOLING_ROOT/scripts/build-ic2.sh"
  else
    ok "One ic2 component registered from the tooling clone, JAR built"
  fi
  # ic2 servers listen on $ISABELLE_HOME_USER/ic2/<name>.sock, and ic2 refuses
  # a socket path over 100 bytes; derived names are at most IC2_NAME_MAX long,
  # and "/ic2/" and ".sock" add 5 bytes each.
  socket_len=$(( ${#isabelle_home_user} + 5 + IC2_NAME_MAX + 5 ))
  if (( socket_len > 100 )); then
    problem "ISABELLE_HOME_USER ($isabelle_home_user) is too long for ic2: server sockets there reach $socket_len bytes, over ic2's limit of 100. Use a shorter home directory for Isabelle (USER_HOME)."
  fi
  if [[ -x "$(command -v systemd-run 2>/dev/null)" ]] && memory_bound_available; then
    ok "systemd user scopes are available for the prover memory bound"
  else
    note "systemd-run --user is unavailable; ic2 servers will start without a memory bound"
  fi
fi

# --- I/Q plugin and token -----------------------------------------------------------

if [[ -n "$isabelle_home_user" ]]; then
  plugin_jar="$isabelle_home_user/jedit/jars/iq_plugin.jar"
  plugin_stamp="$plugin_jar.stamp"
  if [[ ! -f "$plugin_jar" ]]; then
    problem "I/Q plugin is missing; run $TOOLING_ROOT/scripts/install-iq-plugin.sh"
  elif [[ ! -f "$plugin_stamp" ]]; then
    problem "I/Q provenance stamp is missing; rerun $TOOLING_ROOT/scripts/install-iq-plugin.sh"
  elif [[ -z "$autocorrode_rev" ]]; then
    problem "Cannot verify the I/Q plugin until the AutoCorrode submodule is valid."
  else
    stamped_rev="$(sed -n 's/^autocorrode_revision=//p' "$plugin_stamp" | head -n 1)"
    stamped_version="$(sed -n 's/^isabelle_version=//p' "$plugin_stamp" | head -n 1)"
    if [[ "$stamped_rev" == "$autocorrode_rev" && "$stamped_version" == "$isabelle_version" ]]; then
      ok "I/Q plugin provenance matches AutoCorrode and Isabelle."
    else
      problem "I/Q plugin provenance is stale; rerun $TOOLING_ROOT/scripts/install-iq-plugin.sh"
    fi
  fi
fi

if [[ ! -f "$TOKEN_FILE" ]]; then
  problem "I/Q token is missing: $TOKEN_FILE (create: mkdir -p \$(dirname $TOKEN_FILE) && (umask 077; openssl rand -hex 32 > $TOKEN_FILE))"
elif [[ ! -s "$TOKEN_FILE" ]]; then
  problem "I/Q token is empty: $TOKEN_FILE"
elif [[ "$(file_mode "$TOKEN_FILE")" == "600" ]]; then
  ok "I/Q token exists with mode 600: $TOKEN_FILE"
else
  problem "I/Q token must have mode 600 (found $(file_mode "$TOKEN_FILE")): chmod 600 $TOKEN_FILE"
fi

# --- I/R virtual environment --------------------------------------------------------

if ! command -v python3 >/dev/null 2>&1; then
  problem "python3 is not on PATH."
elif ! python3 -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1; then
  problem "Python 3.10 or newer is required."
elif ! command -v openssl >/dev/null 2>&1; then
  problem "OpenSSL is not on PATH."
elif [[ ! -x "$IR_VENV_DIR/bin/python3" ]]; then
  problem "I/R virtual environment is missing; run $TOOLING_ROOT/scripts/setup-ir-venv.sh"
elif [[ ! -f "$IR_VENV_DIR/.requirements-ir.sha256" ]]; then
  problem "I/R virtual environment has no lock fingerprint; rerun setup-ir-venv.sh"
elif [[ "$(<"$IR_VENV_DIR/.requirements-ir.sha256")" != "$(openssl dgst -sha256 "$IR_LOCK_FILE" | awk '{print $NF}')" ]]; then
  problem "I/R virtual environment is stale; rerun $TOOLING_ROOT/scripts/setup-ir-venv.sh"
elif "$IR_VENV_DIR/bin/python3" -c 'import mcp, prompt_toolkit; from mcp.server.fastmcp import Context, FastMCP' >/dev/null 2>&1 &&
     "$IR_VENV_DIR/bin/python3" -m pip check >/dev/null 2>&1; then
  ok "I/R imports succeed with $IR_VENV_DIR/bin/python3"
else
  problem "I/R imports fail in the tooling venv; rerun $TOOLING_ROOT/scripts/setup-ir-venv.sh"
fi
fi

if ((failures == 0)); then
  if ((notes > 0)); then
    echo "All Isabelle tooling checks passed, with $notes note(s)."
  else
    echo "All Isabelle tooling checks passed."
  fi
  exit 0
fi
printf '%d tooling problem(s) found.\n' "$failures"
exit 1
