#!/usr/bin/env bash
# Sourced after common.sh by the installer, MCP launcher and doctor.

PIDE_AI_REVISION=6618654fc847f2996972e8dd8c546a57d704fb84
PIDE_AI_DIR="$TOOLING_ROOT/.pide-ai/$PIDE_AI_REVISION"
# Upstream's optional component with the sledgehammer and build_document
# tools. The pin's etc/components does not list it, so setup registers it on
# its own, after the core.
PIDE_AI_EXTENSIONS_DIR="$PIDE_AI_DIR/Tool_Extensions"

pide_ai_checkout_ok() {
  [[ -f "$PIDE_AI_DIR/etc/components" ]] &&
    [[ "$(git -C "$PIDE_AI_DIR" rev-parse HEAD 2>/dev/null)" == "$PIDE_AI_REVISION" ]] &&
    git -C "$PIDE_AI_DIR" diff --quiet HEAD --
}

# Each PIDE AI component sets one of these settings to its own directory: the
# core's AI, MCP and Symbols, and Tool_Extensions.
PIDE_AI_COMPONENT_VARIABLES=(PIDE_AI_HOME PIDE_MCP_HOME SYMBOLS_HOME PIDE_AI_TOOL_EXTENSIONS_HOME)

# pide_ai_loaded_components: fill PIDE_AI_LOADED_COMPONENTS with each
# directory from which Isabelle2026 loads a PIDE AI component: every component
# whose etc/settings sets one of PIDE_AI_COMPONENT_VARIABLES, and the value
# that getenv gives each. getenv names only the last component to set a
# variable, so a copy registered before the pinned one shows only in the
# components; two copies of Tool_Extensions stop the server with a duplicate
# tool.
PIDE_AI_LOADED_COMPONENTS=()
pide_ai_loaded_components() {
  local components pattern variable dir path seen
  local -a dirs=()
  components="$("$ISABELLE_CMD" getenv -b ISABELLE_COMPONENTS)" ||
    die "Cannot read ISABELLE_COMPONENTS from Isabelle2026."
  pattern="^[[:space:]]*(export[[:space:]]+)?($(IFS='|'; echo "${PIDE_AI_COMPONENT_VARIABLES[*]}"))="
  PIDE_AI_LOADED_COMPONENTS=()
  IFS=: read -r -a dirs <<<"$components"
  for dir in "${dirs[@]}"; do
    if [[ -n "$dir" && -f "$dir/etc/settings" ]] && grep -qE "$pattern" "$dir/etc/settings"; then
      PIDE_AI_LOADED_COMPONENTS+=("$dir")
    fi
  done
  for variable in "${PIDE_AI_COMPONENT_VARIABLES[@]}"; do
    path="$("$ISABELLE_CMD" getenv -b "$variable")" || die "Cannot read $variable from Isabelle2026."
    [[ -n "$path" ]] || continue
    for seen in "${PIDE_AI_LOADED_COMPONENTS[@]}"; do
      [[ "$seen" != "$path" ]] || continue 2
    done
    PIDE_AI_LOADED_COMPONENTS+=("$path")
  done
}

# A read-only check. Running the Isabelle tool itself can compile Scala.
pide_ai_ready() {
  pide_ai_checkout_ok ||
    die "PIDE AI source is missing or differs from $PIDE_AI_REVISION. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh."
  local dir
  pide_ai_loaded_components
  for dir in "${PIDE_AI_LOADED_COMPONENTS[@]}"; do
    [[ "$dir" == "$PIDE_AI_DIR/"* ]] ||
      die "Isabelle2026 loads a PIDE AI component from $dir, outside the pin $PIDE_AI_DIR. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh, which replaces an earlier pin and names any other registration to remove."
  done
  local ai_home mcp_home symbols_home
  ai_home="$("$ISABELLE_CMD" getenv -b PIDE_AI_HOME)" || die "Cannot read PIDE_AI_HOME from Isabelle2026."
  mcp_home="$("$ISABELLE_CMD" getenv -b PIDE_MCP_HOME)" || die "Cannot read PIDE_MCP_HOME from Isabelle2026."
  symbols_home="$("$ISABELLE_CMD" getenv -b SYMBOLS_HOME)" || die "Cannot read SYMBOLS_HOME from Isabelle2026."
  [[ "$ai_home" == "$PIDE_AI_DIR/AI" && "$mcp_home" == "$PIDE_AI_DIR/MCP" &&
     "$symbols_home" == "$PIDE_AI_DIR/Symbols" ]] ||
    die "Isabelle2026 is not using the pinned PIDE AI component. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh."
  [[ -f "$ai_home/lib/isabelle_pide_ai.jar" && -f "$mcp_home/lib/isabelle_pide_mcp.jar" &&
     -f "$symbols_home/lib/symbols.jar" ]] ||
    die "PIDE AI JARs are missing. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh."
}

# pide_ai_extensions_ready: the same for Tool_Extensions, after pide_ai_ready,
# which refuses them from outside the pin. Return 1, saying nothing, when
# Isabelle2026 loads none, as in a user home that setup registered before
# Tool_Extensions: the server then serves the core tools alone, and
# PIDE_AI_EXTENSIONS_ABSENT says so. Die when the pinned ones lack their JAR,
# which Isabelle would compile as the server starts, as for the core's.
# shellcheck disable=SC2034  # for the launcher, setup and doctor
PIDE_AI_EXTENSIONS_ABSENT="Isabelle2026 does not load the PIDE AI Tool_Extensions, which serve the sledgehammer and build_document tools. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh."
pide_ai_extensions_ready() {
  local extensions_home
  extensions_home="$("$ISABELLE_CMD" getenv -b PIDE_AI_TOOL_EXTENSIONS_HOME)" ||
    die "Cannot read PIDE_AI_TOOL_EXTENSIONS_HOME from Isabelle2026."
  [[ -n "$extensions_home" ]] || return 1
  [[ "$extensions_home" == "$PIDE_AI_EXTENSIONS_DIR" ]] ||
    die "Isabelle2026 is not using the pinned PIDE AI Tool_Extensions, which serve the sledgehammer and build_document tools. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh."
  [[ -f "$extensions_home/lib/pide_ai_tool_extensions.jar" ]] ||
    die "The PIDE AI Tool_Extensions JAR is missing. Run $TOOLING_ROOT/scripts/setup-pide-ai.sh."
}

# ---------------------------------------------------------------------------
# Isabelle symbols on disk
#
# Every session must save Isabelle symbols as ASCII escapes (\<open>), which
# Isabelle's batch build reads, never as Unicode glyphs. The server's own -o
# options reach only the session it starts itself: a session started through
# the start_session tool begins from Options.init(), the option defaults plus
# the user's preferences. So the preference carries the setting to every
# session: setup writes it, and the launcher and doctor check it.

PIDE_AI_DISK_OPTION=pide_ai_unicode_symbols_disk

# pide_ai_preferences HOME_USER: the preferences file of an Isabelle user home.
pide_ai_preferences() {
  printf '%s/etc/preferences\n' "$1"
}

# pide_ai_disk_preference FILE: the value that the preferences FILE gives
# PIDE_AI_DISK_OPTION, the last one as Isabelle reads them, or nothing.
pide_ai_disk_preference() {
  [[ -f "$1" ]] || return 0
  sed -nE "s/^[[:space:]]*${PIDE_AI_DISK_OPTION}[[:space:]]*=[[:space:]]*\"?([A-Za-z]*)\"?[[:space:]]*\$/\\1/p" "$1" |
    tail -n 1
}

# pide_ai_jedit_pids HOME_USER: the running Isabelle/jEdit processes of this
# user with HOME_USER as their Isabelle user home. jEdit rewrites the
# preferences from its own copy when it exits.
pide_ai_jedit_pids() {
  local pid
  for pid in $(pgrep -u "$(id -u)" -f 'isabelle\.jedit\.JEdit_Main' 2>/dev/null || true); do
    if tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | grep -qxF "ISABELLE_HOME_USER=$1"; then
      printf '%s\n' "$pid"
    fi
  done
}

# ---------------------------------------------------------------------------
# The server's memory cap
#
# The MCP server is one JVM that starts a Poly/ML prover per session, so one
# cgroup around the server bounds all of them. Poly/ML sizes its heap from the
# machine's physical memory, not from the cgroup, and would grow past the cap
# where a garbage collection would do; each prover's heap is therefore limited
# to what the cap leaves after the JVM.

PIDE_AI_MAX_MEMORY_VARIABLE=ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY
PIDE_AI_MAX_MEMORY_DEFAULT=8G
# Room for the JVM beyond its -Xmx (metaspace, code cache, thread stacks) and
# for the small ML statistics monitor beside each prover.
PIDE_AI_JVM_OVERHEAD_MB=1024
PIDE_AI_MIN_ML_HEAP_MB=1024
# Poly/ML refuses a larger --maxheap.
PIDE_AI_MAX_ML_HEAP_MB=32768

# pide_ai_max_memory: set PIDE_AI_MAX_MEMORY to the configured cap and its
# origin, from the variable, the descriptor's pide_ai_max_memory or the
# default, and PIDE_AI_MAX_MEMORY_MB to it in megabytes, or "none" when the
# cap is off. Dies on a value that is neither.
PIDE_AI_MAX_MEMORY=""
PIDE_AI_MAX_MEMORY_ORIGIN=""
PIDE_AI_MAX_MEMORY_MB=""
pide_ai_max_memory() {
  if [[ -n "${!PIDE_AI_MAX_MEMORY_VARIABLE:-}" ]]; then
    PIDE_AI_MAX_MEMORY="${!PIDE_AI_MAX_MEMORY_VARIABLE}"
    PIDE_AI_MAX_MEMORY_ORIGIN="$PIDE_AI_MAX_MEMORY_VARIABLE"
  elif [[ -n "${PROJECT_CONF[pide_ai_max_memory]:-}" ]]; then
    PIDE_AI_MAX_MEMORY="${PROJECT_CONF[pide_ai_max_memory]}"
    PIDE_AI_MAX_MEMORY_ORIGIN="pide_ai_max_memory in $PROJECT_DESCRIPTOR"
  else
    PIDE_AI_MAX_MEMORY="$PIDE_AI_MAX_MEMORY_DEFAULT"
    PIDE_AI_MAX_MEMORY_ORIGIN="the default"
  fi
  if [[ "$PIDE_AI_MAX_MEMORY" == none ]]; then
    PIDE_AI_MAX_MEMORY_MB=none
  elif ! PIDE_AI_MAX_MEMORY_MB="$(heap_to_megabytes "$PIDE_AI_MAX_MEMORY")" ||
       ((PIDE_AI_MAX_MEMORY_MB == 0)); then
    die "$PIDE_AI_MAX_MEMORY_ORIGIN: expected a size such as 8G or 8192M, or none, found: $PIDE_AI_MAX_MEMORY"
  fi
}

# java_max_heap_mb JAVA_OPTIONS: the last -Xmx of JAVA_OPTIONS in megabytes.
java_max_heap_mb() {
  local option value="" pattern='^-Xmx([0-9]+)([kKmMgG]?)$'
  for option in $1; do
    [[ "$option" =~ $pattern ]] && value="${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
  done
  [[ -n "$value" ]] || return 1
  case "${value#* }" in
    [gG]) echo $(( ${value% *} * 1024 )) ;;
    [mM]) echo "${value% *}" ;;
    [kK]) echo $(( ${value% *} / 1024 )) ;;
    *) echo $(( ${value% *} / 1048576 )) ;;
  esac
}

# pide_ai_ml_max_heap_mb CAP_MB JAVA_OPTIONS: the heap limit of each prover
# under a cap of CAP_MB, for a server JVM started with JAVA_OPTIONS. Dies when
# the cap leaves too little.
pide_ai_ml_max_heap_mb() {
  local cap_mb="$1" java_mb ml_mb
  java_mb="$(java_max_heap_mb "$2")" ||
    die "Cannot find -Xmx in ISABELLE_TOOL_JAVA_OPTIONS of Isabelle2026: $2"
  ml_mb=$((cap_mb - java_mb - PIDE_AI_JVM_OVERHEAD_MB))
  ((ml_mb >= PIDE_AI_MIN_ML_HEAP_MB)) ||
    die "The PIDE AI memory cap $PIDE_AI_MAX_MEMORY ($PIDE_AI_MAX_MEMORY_ORIGIN) leaves less than ${PIDE_AI_MIN_ML_HEAP_MB}M for the provers beside the server JVM (-Xmx${java_mb}m plus ${PIDE_AI_JVM_OVERHEAD_MB}M). Raise it to at least $((java_mb + PIDE_AI_JVM_OVERHEAD_MB + PIDE_AI_MIN_ML_HEAP_MB))M."
  ((ml_mb <= PIDE_AI_MAX_ML_HEAP_MB)) || ml_mb=$PIDE_AI_MAX_ML_HEAP_MB
  echo "$ml_mb"
}

# pide_ai_scope_check: whether a transient user scope with the cap's
# properties can be created here; on failure PIDE_AI_SCOPE_ERROR says why.
PIDE_AI_SCOPE_ERROR=""
pide_ai_scope_check() {
  if ! command -v systemd-run >/dev/null 2>&1; then
    PIDE_AI_SCOPE_ERROR="systemd-run is not on PATH"
    return 1
  fi
  if ! PIDE_AI_SCOPE_ERROR="$(systemd-run --user --scope --collect -q -p MemoryMax=1G \
      -p MemorySwapMax=0 -p OOMPolicy=stop true 2>&1)"; then
    PIDE_AI_SCOPE_ERROR="systemd-run --user failed: ${PIDE_AI_SCOPE_ERROR:-no message}"
    return 1
  fi
  PIDE_AI_SCOPE_ERROR=""
}

# pide_ai_settings: fill PIDE_AI_SETTINGS with the Isabelle2026 settings
# environment of the current directory, as NAME=VALUE entries. The entries
# carry ISABELLE_SETTINGS_PRESENT, so an `isabelle` started in exactly this
# environment, and the settings its JVM reads, keep their values instead of
# reading the settings files again. `isabelle env` would do the same, but it
# stays in between as a parent that signals do not pass.
PIDE_AI_SETTINGS=()
pide_ai_settings() {
  local dump entry
  dump="$(mktemp)"
  if ! "$ISABELLE_CMD" getenv -d "$dump"; then
    rm -f -- "$dump"
    die "Cannot read the Isabelle2026 settings environment."
  fi
  PIDE_AI_SETTINGS=()
  while IFS= read -r -d '' entry; do
    PIDE_AI_SETTINGS+=("$entry")
  done <"$dump"
  rm -f -- "$dump"
  [[ "$(pide_ai_setting ISABELLE_SETTINGS_PRESENT)" == true ]] ||
    die "The Isabelle2026 settings environment lacks ISABELLE_SETTINGS_PRESENT."
}

# pide_ai_setting NAME: the value of NAME in PIDE_AI_SETTINGS.
pide_ai_setting() {
  local entry
  for entry in "${PIDE_AI_SETTINGS[@]}"; do
    if [[ "$entry" == "$1="* ]]; then
      printf '%s\n' "${entry#*=}"
      return 0
    fi
  done
  return 1
}

# pide_ai_limit_ml_heap MB: limit the Poly/ML heap to MB megabytes in the
# ML options of PIDE_AI_SETTINGS, unless they already name a limit.
pide_ai_limit_ml_heap() {
  local i name value
  for i in "${!PIDE_AI_SETTINGS[@]}"; do
    name="${PIDE_AI_SETTINGS[i]%%=*}"
    value="${PIDE_AI_SETTINGS[i]#*=}"
    case "$name" in
      # A non-empty ML_OPTIONS replaces the platform's ML_OPTIONS32 or
      # ML_OPTIONS64, so only then does it need the limit.
      ML_OPTIONS) [[ -n "$value" ]] || continue ;;
      ML_OPTIONS32|ML_OPTIONS64) ;;
      *) continue ;;
    esac
    [[ "$value" == *--maxheap* ]] || PIDE_AI_SETTINGS[i]+=" --maxheap ${1}M"
  done
}
