#!/usr/bin/env bash
set -euo pipefail

# setup-pide-ai.sh in a copy of the tooling scripts whose pin is a local
# commit, against a mock Isabelle2026 that keeps its user components file in
# the test directory, loads the components it registers as Isabelle does, and
# compiles them before each change to that file.

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=test_lib.sh disable=SC1091
source "$TEST_DIR/test_lib.sh"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid

tooling="$TEST_TMP_DIR/tooling"
mkdir -p "$tooling/scripts" "$tooling/.pide-ai"
cp "$TEST_DIR/../scripts/common.sh" "$TEST_DIR/../scripts/pide-ai-common.sh" \
  "$TEST_DIR/../scripts/setup-pide-ai.sh" "$tooling/scripts/"
SCRIPT="$tooling/scripts/setup-pide-ai.sh"
pin="$(pide_ai_pin "$tooling" mock-2026)"
revision="$(basename "$pin")"

home_user="$TEST_TMP_DIR/isabelle-home-user"
components_file="$home_user/etc/components"
mkdir -p "$home_user/etc" "$TEST_TMP_DIR/isabelle2026/bin"
mock="$TEST_TMP_DIR/isabelle2026/bin/isabelle"
cat >"$mock" <<EOF
#!/usr/bin/env bash
set -euo pipefail
components_file=$(printf '%q' "$components_file")
EOF
cat >>"$mock" <<'EOF'
# loaded: the components loaded from the user's components file, each followed
# by those that its etc/components lists. Missing directories load nothing.
loaded() {
  local entry sub
  [[ -f "$components_file" ]] || return 0
  while read -r entry || [[ -n "$entry" ]]; do
    [[ -n "$entry" && "$entry" != '#'* && -d "$entry" ]] || continue
    printf '%s\n' "$entry"
    [[ -f "$entry/etc/components" ]] || continue
    while read -r sub; do
      [[ ! -d "$entry/$sub" ]] || printf '%s\n' "$entry/$sub"
    done <"$entry/etc/components"
  done <"$components_file"
}
# setting VARIABLE: the last loaded component whose settings set VARIABLE.
setting() {
  local dir value=""
  while read -r dir; do
    ! grep -qs "^$1=" "$dir/etc/settings" || value="$dir"
  done < <(loaded)
  printf '%s\n' "$value"
}
# scala_build: Tool_Extensions compiles only against a core.
scala_build() {
  if [[ -n "$(setting PIDE_AI_TOOL_EXTENSIONS_HOME)" && -z "$(setting PIDE_AI_HOME)" ]]; then
    echo "Not found: type PIDE_AI_Tool" >&2
    exit 2
  fi
}
case "$1" in
  version)
    if [[ "${2:-}" == -i ]]; then echo mock-2026; else echo Isabelle2026; fi ;;
  getenv)
    [[ "$2" == -b ]] || exit 64
    case "$3" in
      ISABELLE_HOME_USER) dirname "$(dirname "$components_file")" ;;
      ISABELLE_COMPONENTS) loaded | paste -sd: ;;
      PIDE_AI_HOME|PIDE_MCP_HOME|SYMBOLS_HOME|PIDE_AI_TOOL_EXTENSIONS_HOME) setting "$3" ;;
      *) exit 64 ;;
    esac ;;
  components)
    # Like Isabelle's: compile what is registered, then apply each -u and -x
    # in order, trimming each line and writing back the lines it keeps.
    scala_build
    printf 'components %s\n' "${*:2}" >>"$components_file.log"
    shift
    while (($# >= 2)); do
      case "$1" in
        -u) grep -qxF -- "$2" "$components_file" 2>/dev/null || printf '%s\n' "$2" >>"$components_file" ;;
        -x)
          while read -r entry; do
            [[ "$entry" == "$2" ]] || printf '%s\n' "$entry"
          done <"$components_file" >"$components_file.new"
          mv "$components_file.new" "$components_file" ;;
        *) echo "unexpected mock components option: $1" >&2; exit 64 ;;
      esac
      shift 2
    done ;;
  scala_build) scala_build ;;
  *) echo "unexpected mock isabelle2026 command: $*" >&2; exit 64 ;;
esac
EOF
chmod +x "$mock"
export ISABELLE_TOOLING_ISABELLE2026="$TEST_TMP_DIR/isabelle2026"

pin_dir() {
  local dir="$1/.pide-ai/$2"
  pide_ai_layout "$dir"
  printf '%s\n' "$dir"
}

# An earlier pin of this clone, and a pin of a clone that moved away, are
# replaced together with their Tool_Extensions; other components stay
# registered. The pin's Tool_Extensions is registered beside it. One
# components call removes them all: a call that removed the earlier core alone
# would leave its Tool_Extensions to be compiled without it.
earlier="$(pin_dir "$tooling" "$(printf '1%.0s' {1..40})")"
moved="$TEST_TMP_DIR/moved-clone/.pide-ai/$(printf 'a%.0s' {1..40})"
printf '/opt/other-component\n%s\n%s/Tool_Extensions\n  %s\n%s/Tool_Extensions\n' \
  "$earlier" "$earlier" "$moved" "$moved" >"$components_file"
run_and_capture 0 replace "$SCRIPT"
for replaced in "$earlier" "$earlier/Tool_Extensions" "$moved" "$moved/Tool_Extensions"; do
  grep -qxF "Unregistering the earlier PIDE AI pin $replaced" "$TEST_TMP_DIR/replace.out" ||
    fail "replace: $replaced was not unregistered: $(cat "$TEST_TMP_DIR/replace.out")"
done
grep -qxF "components -x $earlier -x $earlier/Tool_Extensions -x $moved -x $moved/Tool_Extensions" \
  "$components_file.log" || fail "replace: components calls: $(cat "$components_file.log")"
assert_output_contains replace "PIDE AI $revision is ready, with the sledgehammer and build_document tools"
assert_output_contains replace "components -x $pin/Tool_Extensions "
expected_components="/opt/other-component"$'\n'"$pin"$'\n'"$pin/Tool_Extensions"
[[ "$(cat "$components_file")" == "$expected_components" ]] ||
  fail "replace: components file: $(cat "$components_file")"

run_and_capture 0 rerun "$SCRIPT"
[[ "$(cat "$components_file")" == "$expected_components" ]] ||
  fail "rerun: components file: $(cat "$components_file")"

# A user home that registers only the core, as setup did before
# Tool_Extensions, gains the extensions.
printf '%s\n' "$pin" >"$components_file"
run_and_capture 0 core-only "$SCRIPT"
[[ "$(cat "$components_file")" == "$pin"$'\n'"$pin/Tool_Extensions" ]] ||
  fail "core-only: components file: $(cat "$components_file")"

# An earlier Tool_Extensions without its core fails every compilation, so
# components -x cannot remove it: setup names the lines to delete.
printf '%s/Tool_Extensions\n' "$earlier" >"$components_file"
run_and_capture 2 stranded "$SCRIPT"
assert_output_contains stranded "Delete these lines from $components_file, then rerun setup:"
grep -qxF "  $earlier/Tool_Extensions" "$TEST_TMP_DIR/stranded.out" || fail "stranded: $(cat "$TEST_TMP_DIR/stranded.out")"
[[ "$(cat "$components_file")" == "$earlier/Tool_Extensions" ]] || fail "stranded: components file changed"

# The preference that carries ASCII symbols to sessions started with
# start_session: setup writes it, keeps the other preferences, replaces another
# value, and warns while a jEdit of this user home runs, since that jEdit
# rewrites the file when it exits.
preferences="$home_user/etc/preferences"
[[ "$(cat "$preferences")" == "pide_ai_unicode_symbols_disk = false" ]] ||
  fail "replace: preferences: $(cat "$preferences")"
assert_output_contains replace "$preferences sets pide_ai_unicode_symbols_disk = false"
printf '%s\n%s/Tool_Extensions\n' "$pin" "$pin" >"$components_file"
printf '(* generated *)\n\njedit_font_scale = 1.2\npide_ai_unicode_symbols_disk = true\n' >"$preferences"
chmod 640 "$preferences"
(export ISABELLE_HOME_USER="$home_user"; exec -a 'java isabelle.jedit.JEdit_Main' sleep 3) &
jedit=$!
run_and_capture 0 preference "$SCRIPT"
[[ "$(cat "$preferences")" == $'(* generated *)\n\njedit_font_scale = 1.2\npide_ai_unicode_symbols_disk = false' ]] ||
  fail "preference: preferences: $(cat "$preferences")"
assert_output_contains preference "WARNING: Isabelle/jEdit (pid $jedit) uses these preferences"
[[ "$(stat -c %a "$preferences")" == 640 ]] || fail "preference: mode $(stat -c %a "$preferences")"
# With the line in place, a jEdit warns of nothing: it keeps the line if it
# started after it, and setup cannot tell otherwise.
run_and_capture 0 preference-rerun "$SCRIPT"
[[ "$(grep -c pide_ai_unicode_symbols_disk "$preferences")" == 1 ]] || fail "preference-rerun: $(cat "$preferences")"
! grep -q WARNING "$TEST_TMP_DIR/preference-rerun.out" || fail "preference-rerun: warned with the line in place"
wait "$jedit"

# refused NAME EXPECTED LINE...: setup refuses the components file of the given
# lines with the message EXPECTED and leaves the file as it was.
refused() {
  local name="$1" expected="$2" before
  shift 2
  printf '%s\n' "$@" >"$components_file"
  before="$(cat "$components_file")"
  run_and_capture 2 "$name" "$SCRIPT"
  assert_output_contains "$name" "$expected"
  [[ "$(cat "$components_file")" == "$before" ]] || fail "$name: components file changed: $(cat "$components_file")"
}

# Another clone's pin is refused, naming the registered root, not the
# subcomponent Isabelle reports.
other="$(pin_dir "$TEST_TMP_DIR/other-clone" "$(printf 'b%.0s' {1..40})")"
refused other-clone "Another PIDE AI component is registered at $other. Unregister it" "$other"
assert_output_contains other-clone "components -x $other "

# So is another clone's Tool_Extensions, or upstream's registered by hand,
# also when the pinned ones come after it and getenv names only the pinned.
upstream="$TEST_TMP_DIR/isabelle-pide-ai"
pide_ai_layout "$upstream"
for extensions in "$other/Tool_Extensions" "$upstream/Tool_Extensions"; do
  refused other-extensions "Another PIDE AI component is registered at $extensions. Unregister it" "$extensions"
  refused shadowed-extensions "Another PIDE AI component is registered at $extensions. Unregister it" \
    "$pin" "$extensions" "$pin/Tool_Extensions"
done

# Several are named together, each once, and an earlier pin beside them stays
# registered: setup changes nothing before it has checked them all.
refused other-pair "Other PIDE AI components are registered at $other, $other/Tool_Extensions. Unregister them" \
  "$earlier" "$earlier/Tool_Extensions" "$other" "$other/Tool_Extensions"
assert_output_contains other-pair "components -x $other "
assert_output_contains other-pair "components -x $other/Tool_Extensions "
[[ "$(grep -c "components -x $other " "$TEST_TMP_DIR/other-pair.out")" == 1 ]] ||
  fail "other-pair: $(cat "$TEST_TMP_DIR/other-pair.out")"

echo "setup-pide-ai.sh tests passed"
