#!/usr/bin/env bash
# Shared setup for the wrapper tests: a temporary project with a descriptor and
# a mock `isabelle` first on PATH.

TEST_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TEST_TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/isabelle-tooling-test.XXXXXX")"
trap 'rm -rf -- "$TEST_TMP_DIR"' EXIT
TEST_TMP_DIR="$(cd "$TEST_TMP_DIR" && pwd -P)"

mkdir -p "$TEST_TMP_DIR/bin" "$TEST_TMP_DIR/state" "$TEST_TMP_DIR/project/formal/Test"
cp "$TEST_LIB_DIR/fixtures/isabelle" "$TEST_TMP_DIR/bin/isabelle"
chmod +x "$TEST_TMP_DIR/bin/isabelle"
: >"$TEST_TMP_DIR/project/formal/ROOT"
cat >"$TEST_TMP_DIR/project/isabelle-tooling.conf" <<'EOF'
format_version=1
source_rel=.
formal_rel=formal
build_session=Test
session_dir=Test
ic2_base_session=HOL
ic2_max_heap=2G
isabelle_version=Isabelle2026
isabelle_workflow=ic2-iq
EOF
# shellcheck disable=SC2034
PROJECT="$TEST_TMP_DIR/project"

unset ISABELLE_TOOLING_ISABELLE2026
export PATH="$TEST_TMP_DIR/bin:$PATH"
export MOCK_ISABELLE_STATE_DIR="$TEST_TMP_DIR/state"
export MOCK_ISABELLE_LOG="$TEST_TMP_DIR/isabelle.log"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

run_and_capture() {
  local expected_rc="$1"
  local name="$2"
  shift 2
  local output_file="$TEST_TMP_DIR/$name.out"
  local actual_rc
  if "$@" >"$output_file" 2>&1; then
    actual_rc=0
  else
    actual_rc=$?
  fi
  if [[ "$actual_rc" -ne "$expected_rc" ]]; then
    echo "FAIL: $name: expected rc=$expected_rc, found rc=$actual_rc" >&2
    sed -n '1,120p' "$output_file" >&2
    return 1
  fi
}

assert_output_contains() {
  local name="$1"
  local expected="$2"
  if ! grep -Fq -- "$expected" "$TEST_TMP_DIR/$name.out"; then
    echo "FAIL: $name: output did not contain: $expected" >&2
    sed -n '1,120p' "$TEST_TMP_DIR/$name.out" >&2
    return 1
  fi
}

# git_project DIR: a Git repository at DIR holding a copy of the test project,
# committed on main, with Git isolated from the user's configuration.
git_project() {
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
  cp -R "$PROJECT" "$1"
  git -C "$1" init -q -b main
  git -C "$1" add -A
  git -C "$1" commit -qm "test project"
}

# pide_ai_layout DIR: the component layout of PIDE AI at DIR, where each
# component's etc/settings sets its variable to its directory, as upstream's
# do. The top-level etc/components lists AI, MCP and Symbols, not
# Tool_Extensions.
pide_ai_layout() {
  local entry component
  for entry in AI:PIDE_AI_HOME MCP:PIDE_MCP_HOME Symbols:SYMBOLS_HOME \
      Tool_Extensions:PIDE_AI_TOOL_EXTENSIONS_HOME; do
    component="$1/${entry%%:*}"
    mkdir -p "$component/etc" "$component/lib"
    # shellcheck disable=SC2016
    printf '%s="$COMPONENT"\n' "${entry#*:}" >"$component/etc/settings"
  done
  mkdir -p "$1/etc"
  printf 'Symbols\nAI\nMCP\n' >"$1/etc/components"
}

# pide_ai_pin TOOLING VERSION: commit a PIDE AI layout for the Isabelle build
# VERSION as a pin in the tooling copy TOOLING, with its JARs built and, as
# upstream's, ignored by Git; point TOOLING's pide-ai-common.sh at it and
# print its directory.
pide_ai_pin() {
  local stage="$1/.pide-ai/stage" revision
  pide_ai_layout "$stage"
  printf '%s\n' "$2" >"$stage/ISABELLE_VERSION"
  printf 'lib/\n' >"$stage/.gitignore"
  : >"$stage/AI/lib/isabelle_pide_ai.jar"
  : >"$stage/MCP/lib/isabelle_pide_mcp.jar"
  : >"$stage/Symbols/lib/symbols.jar"
  : >"$stage/Tool_Extensions/lib/pide_ai_tool_extensions.jar"
  git -C "$stage" init -q
  git -C "$stage" add -A
  git -C "$stage" commit -qm pin
  revision="$(git -C "$stage" rev-parse HEAD)"
  mv "$stage" "$1/.pide-ai/$revision"
  sed -i "s/^PIDE_AI_REVISION=.*/PIDE_AI_REVISION=$revision/" "$1/scripts/pide-ai-common.sh"
  printf '%s\n' "$1/.pide-ai/$revision"
}

# wait_for_line FILE PATTERN: wait up to ten seconds for a line of FILE to
# match the extended regular expression PATTERN.
wait_for_line() {
  local _
  for _ in $(seq 100); do
    grep -Eq -- "$2" "$1" 2>/dev/null && return 0
    sleep 0.1
  done
  fail "no line matching $2 in $1"
}
