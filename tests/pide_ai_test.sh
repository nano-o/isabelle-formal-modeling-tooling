#!/usr/bin/env bash
set -euo pipefail

# The PIDE AI launcher, extension/bin/pide-ai.sh, in a copy of the tooling
# scripts whose pin is a local commit, against a mock Isabelle2026 whose
# pide_mcp records how it was started, and a mock systemd-run that records its
# arguments and then runs the command as a scope would, in its own process.

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=test_lib.sh disable=SC1091
source "$TEST_DIR/test_lib.sh"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid

tooling="$TEST_TMP_DIR/tooling"
mkdir -p "$tooling/scripts" "$tooling/extension/bin" "$tooling/.pide-ai"
cp "$TEST_DIR/../scripts/common.sh" "$TEST_DIR/../scripts/pide-ai-common.sh" "$tooling/scripts/"
cp "$TEST_DIR/../extension/bin/pide-ai.sh" "$tooling/extension/bin/"
LAUNCHER="$tooling/extension/bin/pide-ai.sh"

# The pin, with its JARs already built, and a copy of upstream's components.
pin="$(pide_ai_pin "$tooling" mock-2026)"
upstream="$TEST_TMP_DIR/isabelle-pide-ai"
pide_ai_layout "$upstream"

run_and_capture 2 wrong-workflow "$tooling/extension/bin/pide-ai.sh" --project-root "$PROJECT"
assert_output_contains wrong-workflow "requires isabelle_workflow=pide-ai"
sed -i '/^isabelle_workflow=/d' "$PROJECT/isabelle-tooling.conf"
home_user="$TEST_TMP_DIR/isabelle-home-user"
preferences="$home_user/etc/preferences"
mkdir -p "$home_user/etc"
export MOCK_RECORD="$TEST_TMP_DIR/server.record" MOCK_SYSTEMD_LOG="$TEST_TMP_DIR/systemd-run.log"

# Isabelle2026: settings from MOCK_ML_OPTIONS* and the dump that `getenv -d`
# writes, like the real one, with ISABELLE_SETTINGS_PRESENT; pide_mcp records
# its pid, directory, arguments and ML options, and exits with MOCK_SERVER_RC.
mkdir -p "$TEST_TMP_DIR/isabelle2026/bin"
mock="$TEST_TMP_DIR/isabelle2026/bin/isabelle"
cat >"$mock" <<EOF
#!/usr/bin/env bash
set -euo pipefail
pin=$(printf '%q' "$pin")
home_user=$(printf '%q' "$home_user")
EOF
cat >>"$mock" <<'EOF'
case "$1" in
  version) echo Isabelle2026 ;;
  getenv)
    if [[ "$2" == -d ]]; then
      export ISABELLE_SETTINGS_PRESENT=true ISABELLE_HOME_USER="$home_user"
      export ML_OPTIONS="${MOCK_ML_OPTIONS-}" ML_OPTIONS32="${MOCK_ML_OPTIONS32---minheap 500}"
      export ML_OPTIONS64="--minheap 1000" ISABELLE_TOOL_JAVA_OPTIONS="${MOCK_JAVA_OPTIONS--Xms512m -Xmx4g -Xss16m}"
      printenv -0 >"$3"
      exit 0
    fi
    # The pinned core and MOCK_EXTENSIONS, a list of Tool_Extensions
    # directories in the order they load, of which getenv names the last.
    extensions="${MOCK_EXTENSIONS-$pin/Tool_Extensions}"
    case "$3" in
      ISABELLE_COMPONENTS) echo "$pin:$pin/Symbols:$pin/AI:$pin/MCP${extensions:+:$extensions}" ;;
      PIDE_AI_HOME) echo "$pin/AI" ;;
      PIDE_MCP_HOME) echo "$pin/MCP" ;;
      SYMBOLS_HOME) echo "$pin/Symbols" ;;
      PIDE_AI_TOOL_EXTENSIONS_HOME) echo "${extensions##*:}" ;;
      ISABELLE_HOME_USER) echo "$home_user" ;;
      *) exit 64 ;;
    esac ;;
  pide_mcp)
    {
      echo "pid=$$"
      echo "cwd=$PWD"
      echo "args=$*"
      echo "settings=${ISABELLE_SETTINGS_PRESENT-unset}"
      echo "ML_OPTIONS=${ML_OPTIONS-unset}"
      echo "ML_OPTIONS32=${ML_OPTIONS32-unset}"
      echo "ML_OPTIONS64=${ML_OPTIONS64-unset}"
    } >"$MOCK_RECORD"
    exit "${MOCK_SERVER_RC:-0}" ;;
  *) echo "unexpected mock isabelle2026 command: $*" >&2; exit 64 ;;
esac
EOF
chmod +x "$mock"
export ISABELLE_TOOLING_ISABELLE2026="$TEST_TMP_DIR/isabelle2026"

# systemd-run: logs each call; fails like a missing user bus when
# MOCK_SYSTEMD_FAIL is set; otherwise runs the command after `--`, or the last
# argument of the availability probe.
cat >"$TEST_TMP_DIR/bin/systemd-run" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MOCK_SYSTEMD_LOG"
if [[ "$*" == *--help* ]]; then
  echo "${MOCK_SYSTEMD_HELP-  --expand-environment=BOOL  Control expansion of environment variables}"
  exit 0
fi
if [[ -n "${MOCK_SYSTEMD_FAIL:-}" ]]; then
  echo "Failed to connect to bus: No medium found" >&2
  exit 1
fi
for ((i = 1; i <= $#; i++)); do
  if [[ "${!i}" == -- ]]; then
    shift "$i"
    exec "$@"
  fi
done
exec "${!#}"
EOF
chmod +x "$TEST_TMP_DIR/bin/systemd-run"

# launch NAME RC [VAR=VALUE...]: run the launcher from the project with the
# given environment, expecting exit status RC, and record its pid.
launch() {
  local name="$1" rc="$2"
  shift 2
  rm -f "$MOCK_RECORD" "$MOCK_SYSTEMD_LOG"
  : >"$MOCK_SYSTEMD_LOG"
  local actual=0
  (cd "$PROJECT" && exec env "$@" "$LAUNCHER") >"$TEST_TMP_DIR/$name.out" 2>&1 </dev/null &
  LAUNCHER_PID=$!
  wait "$LAUNCHER_PID" || actual=$?
  [[ "$actual" -eq "$rc" ]] || { sed -n '1,40p' "$TEST_TMP_DIR/$name.out" >&2; fail "$name: expected rc=$rc, found rc=$actual"; }
}

record() {
  [[ -f "$MOCK_RECORD" ]] || fail "the server did not run"
  sed -n "s/^$1=//p" "$MOCK_RECORD"
}

server_args="pide_mcp -d $PROJECT/formal -R Test -o pide_ai_unicode_symbols_disk=false"

# Without the preference, sessions that start_session starts would save
# Unicode glyphs: the launcher refuses. A preference of true is no better.
launch no-preference 2
assert_output_contains no-preference "$preferences does not set pide_ai_unicode_symbols_disk = false"
[[ ! -f "$MOCK_RECORD" ]] || fail "no-preference: the server ran"
printf 'pide_ai_unicode_symbols_disk = "true"\n' >"$preferences"
launch preference-true 2
printf 'other = 1\npide_ai_unicode_symbols_disk = true\n  pide_ai_unicode_symbols_disk=false\n' >"$preferences"

# The default: an 8G scope around the server, which keeps the launcher's pid,
# directory and exit status, and Poly/ML heaps limited to 8G - 4G - 1G.
launch default 0
assert_output_contains default "PIDE AI memory cap: 8G (the default), Poly/ML heap limit 3072M per prover"
[[ "$(record args)" == "$server_args" ]] || fail "default: server arguments: $(record args)"
[[ "$(record pid)" == "$LAUNCHER_PID" ]] || fail "default: the server does not keep the launcher's pid"
[[ "$(record cwd)" == "$PROJECT" ]] || fail "default: server directory $(record cwd)"
[[ "$(record settings)" == true ]] || fail "default: the server does not get the settings environment"
[[ "$(record ML_OPTIONS32)" == "--minheap 500 --maxheap 3072M" ]] || fail "default: ML_OPTIONS32=$(record ML_OPTIONS32)"
[[ "$(record ML_OPTIONS64)" == "--minheap 1000 --maxheap 3072M" ]] || fail "default: ML_OPTIONS64=$(record ML_OPTIONS64)"
[[ "$(record ML_OPTIONS)" == "" ]] || fail "default: an empty ML_OPTIONS must stay empty: $(record ML_OPTIONS)"
scope_call="$(grep -- ' -- ' "$MOCK_SYSTEMD_LOG")"
[[ "$scope_call" == "--user --scope --collect --unit=pide-ai-project-$LAUNCHER_PID.scope -p MemoryMax=8192M -p MemorySwapMax=0 -p OOMPolicy=stop --expand-environment=no -- $mock $server_args" ]] ||
  fail "default: systemd-run call: $scope_call"
grep -qx -- '--user --scope --collect -q -p MemoryMax=1G -p MemorySwapMax=0 -p OOMPolicy=stop true' "$MOCK_SYSTEMD_LOG" ||
  fail "default: no availability probe: $(cat "$MOCK_SYSTEMD_LOG")"
! grep -q Tool_Extensions "$TEST_TMP_DIR/default.out" || fail "default: warned about Tool_Extensions"

# Without Tool_Extensions, as in a user home that setup has not seen since
# they were added, the server starts with the core tools and a warning.
launch no-extensions 0 MOCK_EXTENSIONS=
assert_output_contains no-extensions "WARNING: Isabelle2026 does not load the PIDE AI Tool_Extensions"
assert_output_contains no-extensions "The server starts without the sledgehammer and build_document tools."
[[ "$(record args)" == "$server_args" ]] || fail "no-extensions: server arguments: $(record args)"

# Tool_Extensions from outside the pin are a conflict, also when the pinned
# ones load after them and getenv names only the pinned: the server would
# serve the other copy's tools, or stop on a duplicate tool.
for extensions in "$upstream/Tool_Extensions" "$upstream/Tool_Extensions:$pin/Tool_Extensions"; do
  launch foreign-extensions 2 MOCK_EXTENSIONS="$extensions"
  assert_output_contains foreign-extensions "Isabelle2026 loads a PIDE AI component from $upstream/Tool_Extensions, outside the pin $pin."
  [[ ! -f "$MOCK_RECORD" ]] || fail "foreign-extensions: the server ran"
done

# The pinned Tool_Extensions without their JAR, which the server would compile
# as it starts: setup builds it, as it does the core's.
mv "$pin/Tool_Extensions/lib/pide_ai_tool_extensions.jar" "$TEST_TMP_DIR/extensions.jar"
launch no-extensions-jar 2
assert_output_contains no-extensions-jar "The PIDE AI Tool_Extensions JAR is missing. Run $tooling/scripts/setup-pide-ai.sh."
[[ ! -f "$MOCK_RECORD" ]] || fail "no-extensions-jar: the server ran"
mv "$TEST_TMP_DIR/extensions.jar" "$pin/Tool_Extensions/lib/pide_ai_tool_extensions.jar"

launch exit-status 7 MOCK_SERVER_RC=7

# An older systemd-run without --expand-environment.
launch old-systemd 0 MOCK_SYSTEMD_HELP=
grep -q -- '-p OOMPolicy=stop -- ' "$MOCK_SYSTEMD_LOG" || fail "old-systemd: $(cat "$MOCK_SYSTEMD_LOG")"

# The variable, then the descriptor's key, then the default; sizes in G, M or
# megabytes; Poly/ML refuses a heap limit over 32G.
printf 'pide_ai_max_memory=10G\n' >>"$PROJECT/isabelle-tooling.conf"
launch descriptor 0
assert_output_contains descriptor "PIDE AI memory cap: 10G (pide_ai_max_memory in $PROJECT/isabelle-tooling.conf), Poly/ML heap limit 5120M"
grep -q -- '-p MemoryMax=10240M ' "$MOCK_SYSTEMD_LOG" || fail "descriptor: $(cat "$MOCK_SYSTEMD_LOG")"
launch variable 0 ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY=12288
assert_output_contains variable "PIDE AI memory cap: 12288 (ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY), Poly/ML heap limit 7168M"
launch large 0 ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY=64G
[[ "$(record ML_OPTIONS32)" == "--minheap 500 --maxheap 32768M" ]] || fail "large: ML_OPTIONS32=$(record ML_OPTIONS32)"
sed -i '/^pide_ai_max_memory=/d' "$PROJECT/isabelle-tooling.conf"

launch malformed 2 ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY=8GB
assert_output_contains malformed "ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY: expected a size such as 8G or 8192M, or none, found: 8GB"
launch too-small 2 ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY=4G
assert_output_contains too-small "Raise it to at least 6144M."
launch other-xmx 0 MOCK_JAVA_OPTIONS='-Xmx2048m -Xss16m'
assert_output_contains other-xmx "Poly/ML heap limit 5120M"

# A limit in the ML options stays; a non-empty ML_OPTIONS, which replaces the
# platform's options, gets one too.
launch own-limit 0 MOCK_ML_OPTIONS32='--minheap 500 --maxheap 2G' MOCK_ML_OPTIONS='--minheap 700'
[[ "$(record ML_OPTIONS32)" == "--minheap 500 --maxheap 2G" ]] || fail "own-limit: ML_OPTIONS32=$(record ML_OPTIONS32)"
[[ "$(record ML_OPTIONS)" == "--minheap 700 --maxheap 3072M" ]] || fail "own-limit: ML_OPTIONS=$(record ML_OPTIONS)"

# No user scope: refuse rather than start uncapped, unless the cap is off.
launch no-scope 2 MOCK_SYSTEMD_FAIL=1
assert_output_contains no-scope "Cannot cap the PIDE AI server's memory: systemd-run --user failed: Failed to connect to bus: No medium found."
assert_output_contains no-scope "set ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY=none"
[[ ! -f "$MOCK_RECORD" ]] || fail "no-scope: the server ran"
launch none 0 MOCK_SYSTEMD_FAIL=1 ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY=none
assert_output_contains none "WARNING: the PIDE AI server runs without a memory cap (ISABELLE_TOOLING_PIDE_AI_MAX_MEMORY is none)."
[[ ! -s "$MOCK_SYSTEMD_LOG" ]] || fail "none: systemd-run ran: $(cat "$MOCK_SYSTEMD_LOG")"
[[ "$(record args)" == "$server_args" && "$(record pid)" == "$LAUNCHER_PID" ]] || fail "none: $(cat "$MOCK_RECORD")"
[[ "$(record ML_OPTIONS32)" == unset ]] || fail "none: the heap limit applies only with a cap"

# macOS: no scope, but each prover's heap limit.
mkdir -p "$TEST_TMP_DIR/darwin"
printf '#!/usr/bin/env bash\necho Darwin\n' >"$TEST_TMP_DIR/darwin/uname"
chmod +x "$TEST_TMP_DIR/darwin/uname"
launch darwin 0 PATH="$TEST_TMP_DIR/darwin:$PATH" MOCK_SYSTEMD_FAIL=1
assert_output_contains darwin "WARNING: macOS cannot cap the PIDE AI server as a whole; each prover's heap is limited to 3072M"
[[ ! -s "$MOCK_SYSTEMD_LOG" ]] || fail "darwin: systemd-run ran"
[[ "$(record ML_OPTIONS32)" == "--minheap 500 --maxheap 3072M" && "$(record pid)" == "$LAUNCHER_PID" ]] ||
  fail "darwin: $(cat "$MOCK_RECORD")"

echo "pide-ai.sh tests passed"
