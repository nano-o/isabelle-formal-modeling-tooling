#!/usr/bin/env bash
set -euo pipefail

# setup-pide-ai.sh in a copy of the tooling scripts whose pin is a local
# commit, against a mock Isabelle2026 that keeps its user components file in
# the test directory.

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

# The pin: the component layout of PIDE AI, with its JARs already built.
# Tool_Extensions is not in the pin's etc/components.
stage="$tooling/.pide-ai/stage"
for component in AI MCP Symbols Tool_Extensions; do
  mkdir -p "$stage/$component/lib"
done
mkdir "$stage/etc"
printf 'Symbols\nAI\nMCP\n' >"$stage/etc/components"
printf 'mock-2026\n' >"$stage/ISABELLE_VERSION"
: >"$stage/AI/lib/isabelle_pide_ai.jar"
: >"$stage/MCP/lib/isabelle_pide_mcp.jar"
: >"$stage/Symbols/lib/symbols.jar"
: >"$stage/Tool_Extensions/lib/pide_ai_tool_extensions.jar"
git -C "$stage" init -q
git -C "$stage" add -A
git -C "$stage" commit -qm pin
revision="$(git -C "$stage" rev-parse HEAD)"
pin="$tooling/.pide-ai/$revision"
mv "$stage" "$pin"
sed -i "s/^PIDE_AI_REVISION=.*/PIDE_AI_REVISION=$revision/" "$tooling/scripts/pide-ai-common.sh"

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
case "$1 ${2:-}" in
  "version -i") echo mock-2026 ;;
  "version ") echo Isabelle2026 ;;
  "getenv -b")
    case "$3" in
      ISABELLE_HOME_USER) dirname "$(dirname "$components_file")"; exit 0 ;;
      PIDE_AI_HOME) sub=AI ;;
      PIDE_MCP_HOME) sub=MCP ;;
      SYMBOLS_HOME) sub=Symbols ;;
      PIDE_AI_TOOL_EXTENSIONS_HOME) sub="" ;;
      *) exit 64 ;;
    esac
    # A pin's etc/components brings its AI, MCP and Symbols; Tool_Extensions
    # is a component of its own.
    value=""
    if [[ -f "$components_file" ]]; then
      while read -r entry; do
        if [[ -z "$sub" ]]; then
          [[ "$entry" != */Tool_Extensions || ! -d "$entry" ]] || value="$entry"
        elif [[ "$entry" != */Tool_Extensions && -d "$entry/$sub" ]]; then
          value="$entry/$sub"
        fi
      done <"$components_file"
    fi
    printf '%s\n' "$value" ;;
  "components -u")
    grep -qxF -- "$3" "$components_file" 2>/dev/null || printf '%s\n' "$3" >>"$components_file" ;;
  "components -x")
    # Isabelle trims each line and writes back the lines it keeps.
    while read -r entry; do
      [[ "$entry" == "$3" ]] || printf '%s\n' "$entry"
    done <"$components_file" >"$components_file.new"
    mv "$components_file.new" "$components_file" ;;
  "scala_build ") ;;
  *) echo "unexpected mock isabelle2026 command: $*" >&2; exit 64 ;;
esac
EOF
chmod +x "$mock"
export ISABELLE_TOOLING_ISABELLE2026="$TEST_TMP_DIR/isabelle2026"

pin_dir() {
  local dir="$1/.pide-ai/$2"
  mkdir -p "$dir/AI" "$dir/MCP" "$dir/Symbols" "$dir/Tool_Extensions"
  printf '%s\n' "$dir"
}

# An earlier pin of this clone, and a pin of a clone that moved away, are
# replaced together with their Tool_Extensions; other components stay
# registered. The pin's Tool_Extensions is registered beside it.
earlier="$(pin_dir "$tooling" "$(printf '1%.0s' {1..40})")"
moved="$TEST_TMP_DIR/moved-clone/.pide-ai/$(printf 'a%.0s' {1..40})"
printf '/opt/other-component\n%s\n%s/Tool_Extensions\n  %s\n%s/Tool_Extensions\n' \
  "$earlier" "$earlier" "$moved" "$moved" >"$components_file"
run_and_capture 0 replace "$SCRIPT"
for replaced in "$earlier" "$earlier/Tool_Extensions" "$moved" "$moved/Tool_Extensions"; do
  grep -qxF "Unregistering the earlier PIDE AI pin $replaced" "$TEST_TMP_DIR/replace.out" ||
    fail "replace: $replaced was not unregistered: $(cat "$TEST_TMP_DIR/replace.out")"
done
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

# The preference that carries ASCII symbols to sessions started with
# start_session: setup writes it, keeps the other preferences, replaces another
# value, and warns while a jEdit of this user home runs, since that jEdit
# rewrites the file when it exits.
preferences="$home_user/etc/preferences"
[[ "$(cat "$preferences")" == "pide_ai_unicode_symbols_disk = false" ]] ||
  fail "replace: preferences: $(cat "$preferences")"
assert_output_contains replace "$preferences sets pide_ai_unicode_symbols_disk = false"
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

# Another clone's pin is refused, naming the registered root, not the
# subcomponent Isabelle reports.
other="$(pin_dir "$TEST_TMP_DIR/other-clone" "$(printf 'b%.0s' {1..40})")"
printf '%s\n' "$other" >"$components_file"
run_and_capture 2 other-clone "$SCRIPT"
assert_output_contains other-clone "Another PIDE AI component is registered at $other. Unregister it"
assert_output_contains other-clone "components -x $other "
[[ "$(cat "$components_file")" == "$other" ]] || fail "other-clone: components file changed"

# So is another clone's Tool_Extensions, or upstream's registered by hand.
for extensions in "$other/Tool_Extensions" "$TEST_TMP_DIR/isabelle-pide-ai/Tool_Extensions"; do
  mkdir -p "$extensions"
  printf '%s\n' "$extensions" >"$components_file"
  run_and_capture 2 other-extensions "$SCRIPT"
  assert_output_contains other-extensions "Another PIDE AI component is registered at $extensions. Unregister it"
  [[ "$(cat "$components_file")" == "$extensions" ]] || fail "other-extensions: components file changed"
done

echo "setup-pide-ai.sh tests passed"
