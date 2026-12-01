#!/bin/sh
# Fails when the Lineform agent skill (skills/lineform) and the app disagree, then smoke-tests
# the `lineform` command with `open` stubbed. Runs in CI (no Xcode needed) and before a release.
#
#   sh scripts/check-lineform-skill.sh
#
# Checks:
#   1. every `lineform <command>` that SKILL.md or README.md uses is in `lineform help`, and
#      every command in the help is handled by the script;
#   2. the script's bundle id is the app's (com.lineform.app) and its iCloud folder is the
#      container in DocumentFolderResolver.swift;
#   3. every rendering feature the help or SKILL.md names has an entry in MarkdownReference;
#   4. SKILL.md's version is the script's VERSION;
#   5. the command itself works (new from an argument and from stdin, a name clash makes " 2",
#      folder, opening files, failures exit non-zero), names notes exactly as DocumentNaming
#      does (the expected names from DocumentNamingTests.swift), and `watch` opens each burst
#      of writes once, both polling and through fswatch.
# When this fails after an app change, update skills/lineform (and bump its version).

# The expect '...' conditions are single-quoted on purpose: eval expands them later.
# shellcheck disable=SC2016

set -u

root=$(cd "$(dirname "$0")/.." && pwd)
skill_dir="$root/skills/lineform"
script="$skill_dir/bin/lineform"
skill_md="$skill_dir/SKILL.md"
readme_md="$skill_dir/README.md"
reference="$root/Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownReference.swift"
resolver="$root/Packages/LineformCore/Sources/LineformCore/Documents/DocumentFolderResolver.swift"
pbxproj="$root/Lineform.xcodeproj/project.pbxproj"
app_bundle_id="com.lineform.app"

failures=0
fail() { printf 'FAIL: %s\n' "$*"; failures=$((failures + 1)); }
pass() { printf 'ok:   %s\n' "$*"; }

for f in "$script" "$skill_md" "$readme_md" "$reference" "$resolver" "$pbxproj"; do
    [ -f "$f" ] || { printf 'FAIL: missing %s\n' "$f"; exit 1; }
done

help=$(sh "$script" help) || { printf 'FAIL: lineform help exited non-zero\n'; exit 1; }

# ---------------------------------------------------------------------------------------------
# 1. Commands
help_commands=$(printf '%s\n' "$help" | sed -n 's/^  lineform \([a-z][a-z-]*\).*/\1/p' | sort -u)
[ -n "$help_commands" ] || fail "no commands found in 'lineform help'"

used_commands=$(cat "$skill_md" "$readme_md" | grep -o '`lineform [a-z][a-z-]*' | sed 's/^`lineform //' | sort -u)
for c in $used_commands; do
    if printf '%s\n' "$help_commands" | grep -qx "$c"; then
        pass "skill uses 'lineform $c', and the help lists it"
    else
        fail "SKILL.md or README.md uses 'lineform $c', but 'lineform help' does not list it"
    fi
done
for c in $help_commands; do
    if grep -Eq "^    ($c|$c\|.*)\)" "$script"; then
        pass "help lists '$c', and the script handles it"
    else
        fail "'lineform help' lists '$c', but the script has no case for it"
    fi
done

# ---------------------------------------------------------------------------------------------
# 2. Bundle id and iCloud container
script_bundle=$(sed -n 's/^BUNDLE_ID="\(.*\)"$/\1/p' "$script")
if [ "$script_bundle" = "$app_bundle_id" ] && grep -q "PRODUCT_BUNDLE_IDENTIFIER = $app_bundle_id;" "$pbxproj"; then
    pass "bundle id $script_bundle matches the app"
else
    fail "script BUNDLE_ID '$script_bundle' is not the app's $app_bundle_id (or the project no longer uses it)"
fi
for f in "$skill_md" "$readme_md" "$root/web/hooks.html"; do
    [ -f "$f" ] || continue
    for id in $(grep -o 'open -b [A-Za-z0-9.-]*' "$f" | sed 's/^open -b //' | sort -u); do
        [ "$id" = "$app_bundle_id" ] || fail "$(basename "$f") opens with bundle id '$id', not $app_bundle_id"
    done
done

container=$(sed -n 's/.*containerIdentifier = "\(iCloud\.[^"]*\)".*/\1/p' "$resolver" | head -n 1)
if [ -z "$container" ]; then
    fail "could not read containerIdentifier from DocumentFolderResolver.swift"
else
    # iCloud.com.lineform.app is the folder iCloud~com~lineform~app in ~/Library/Mobile Documents.
    expected_folder="Library/Mobile Documents/$(printf '%s' "$container" | tr '.' '~')/Documents"
    script_folder=$(sed -n 's/^ICLOUD_FOLDER="\$HOME\/\(.*\)"$/\1/p' "$script")
    if [ "$script_folder" = "$expected_folder" ]; then
        pass "iCloud folder matches container $container"
    else
        fail "script ICLOUD_FOLDER '~/$script_folder' is not the container $container (~/$expected_folder)"
    fi
fi

# ---------------------------------------------------------------------------------------------
# 3. Rendering features against MarkdownReference
# A literal is in the reference when a row has exactly that syntax (Swift-escaped).
in_reference() {
    escaped=$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')
    grep -Fq "syntax: \"$escaped\"" "$reference"
}

# The help's "What Lineform renders" entries: two-space indent, the syntax, 3+ spaces, a note.
renders=$(printf '%s\n' "$help" | sed -n '/^What Lineform renders/,/^$/p' | sed '1d')
[ -n "$renders" ] || fail "'lineform help' has no 'What Lineform renders' section"
literals=$(printf '%s\n' "$renders" | awk '/^  [^ ]/ { s = substr($0, 3); i = index(s, "   "); if (i > 0) s = substr(s, 1, i - 1); print s }')
old_ifs=$IFS
IFS='
'
for lit in $literals; do
    if in_reference "$lit"; then
        pass "help renders '$lit' (in MarkdownReference)"
    else
        fail "help names '$lit' under What Lineform renders, but MarkdownReference has no such row"
    fi
done

# SKILL.md's "Markdown that renders" section: every `span` must be a reference row, a
# command, or something the help's render list already says.
section=$(sed -n '/^## 2\. Markdown that renders/,/^## /p' "$skill_md")
[ -n "$section" ] || fail "SKILL.md has no '## 2. Markdown that renders' section"
spans=$(printf '%s\n' "$section" | grep -o '`[^`]*`' | sed 's/^`//; s/`$//')
for span in $spans; do
    case "$span" in lineform*) continue ;; esac
    if in_reference "$span"; then
        pass "SKILL.md names '$span' (in MarkdownReference)"
    elif printf '%s\n' "$renders" | grep -Fq -- "$span"; then
        pass "SKILL.md names '$span' (in the help's render list)"
    else
        fail "SKILL.md names '$span', which is neither a MarkdownReference row nor in 'lineform help'"
    fi
done
IFS=$old_ifs

# Features named in words: each needs its reference row.
check_feature() { # pattern (grep -Ei), reference literal, label
    if printf '%s\n%s\n' "$help" "$(cat "$skill_md")" | grep -Eiq -- "$1"; then
        if in_reference "$2"; then
            pass "feature '$3' is in MarkdownReference ($2)"
        else
            fail "the skill or help names '$3', but MarkdownReference has no '$2' row"
        fi
    fi
}
check_feature 'callout' '> [!NOTE]' 'callouts'
check_feature 'table' '| a | b |' 'tables'
check_feature 'task' '- [ ] to do' 'task lists'
check_feature 'mermaid' '```mermaid' 'Mermaid'
check_feature 'math|latex' '$x^2 + y^2$' 'inline math'
check_feature 'math block|\$\$' '$$…$$' 'math blocks'
check_feature '\\\(' '\(x^2\)  \[…\]' 'backslash math'
check_feature 'highlighted by language|fenced code' '```swift' 'code highlighting'
check_feature 'image' '![alt](url)' 'images'
check_feature 'data:image' '![alt](url)' 'embedded pictures'
check_feature 'slide|present' '---' 'slides'
check_feature 'front matter' '---' 'front matter'

# ---------------------------------------------------------------------------------------------
# 4. Version
script_version=$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "$script")
skill_version=$(awk 'NR == 1 && /^---$/ { f = 1; next } f && /^---$/ { exit } f' "$skill_md" | sed -n 's/^ *version: *"\{0,1\}\([^"]*\)"\{0,1\} *$/\1/p' | head -n 1)
if [ -n "$script_version" ] && [ "$script_version" = "$skill_version" ] \
    && [ "$(sh "$script" version)" = "lineform $script_version" ]; then
    pass "SKILL.md version $skill_version matches the script"
else
    fail "SKILL.md version '$skill_version' is not the script's VERSION '$script_version'"
fi

# ---------------------------------------------------------------------------------------------
# 5. Smoke tests, with `open` and `mdfind` stubbed and a throwaway HOME and notes folder.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/lineform-check.XXXXXX") || { printf 'FAIL: mktemp\n'; exit 1; }
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT HUP INT TERM
stubs="$tmp/stubs"
mkdir -p "$stubs" "$tmp/home"
cat > "$stubs/open" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$LINEFORM_TEST_OPEN_LOG"
EOF
cat > "$stubs/mdfind" <<'EOF'
#!/bin/sh
[ -n "${LINEFORM_TEST_NOT_INSTALLED:-}" ] || printf '/Applications/Lineform.app\n'
EOF
chmod +x "$stubs/open" "$stubs/mdfind"
notes="$tmp/notes"
log="$tmp/open.log"
: > "$log"

# Only the stubs and the system folders: a real fswatch or open must not leak in.
sandbox_path="$stubs:/usr/bin:/bin:/usr/sbin:/sbin"
run() { # run the command in the sandbox
    HOME="$tmp/home" PATH="$sandbox_path" LINEFORM_FOLDER="$notes" LINEFORM_TEST_OPEN_LOG="$log" \
        sh "$script" "$@"
}
expect() { # condition-command, label
    if eval "$1"; then pass "$2"; else fail "$2"; fi
}

out=$(run new "# Hello world" 2>&1); status=$?
expect '[ "$status" -eq 0 ] && [ "$out" = "$notes/Hello world.md" ]' "new from an argument creates 'Hello world.md'"
expect '[ "$(cat "$notes/Hello world.md")" = "# Hello world" ]' "new writes the text verbatim"
expect 'grep -Fqx -- "-b com.lineform.app $notes/Hello world.md" "$log"' "new opens the note with open -b com.lineform.app"

printf '\n\n## From stdin\nBody line\n' > "$tmp/stdin.md"
out=$(run new < "$tmp/stdin.md" 2>&1); status=$?
expect '[ "$status" -eq 0 ] && [ "$out" = "$notes/From stdin.md" ]' "new from stdin is named from the first non-empty line"
expect 'cmp -s "$tmp/stdin.md" "$notes/From stdin.md"' "new from stdin keeps the bytes (blank lines, trailing newline)"

out=$(run new "# Hello world" 2>&1); status=$?
expect '[ "$status" -eq 0 ] && [ "$out" = "$notes/Hello world 2.md" ]' "a name clash creates 'Hello world 2.md'"
expect '[ "$(cat "$notes/Hello world.md")" = "# Hello world" ]' "a name clash leaves the first note alone"

# Naming parity with the app: every name below is an expected value from
# Packages/LineformCore/Tests/LineformCoreTests/DocumentNamingTests.swift (DocumentNaming is
# what Lineform and its Share extensions name notes with). "-" means no note is made.
# "Untitled" is localized like the app's, so any of its six translations passes.
untitled_names='|Untitled|Sin título|Sans titre|Ohne Titel|名称未設定|未命名|'
name_case() { # text (printf %b), expected base name, test name
    rm -rf "$tmp/naming"
    mkdir -p "$tmp/naming"
    printf '%b' "$1" > "$tmp/case.txt"
    got=$(LINEFORM_FOLDER="$tmp/naming" HOME="$tmp/home" PATH="$sandbox_path" LINEFORM_TEST_OPEN_LOG="$log" \
        sh "$script" new < "$tmp/case.txt" 2>/dev/null); st=$?
    got=$(basename "$got" .md)
    if [ "$2" = "-" ]; then
        if [ "$st" -ne 0 ] && [ -z "$(ls -A "$tmp/naming")" ]; then pass "naming: $3 (no note)"; else fail "naming: $3: expected no note, got '$got'"; fi
    elif [ "$2" = "Untitled" ]; then
        case "$untitled_names" in *"|$got|"*) pass "naming: $3 -> $got" ;; *) fail "naming: $3: expected Untitled, got '$got'" ;; esac
    elif [ "$st" -eq 0 ] && [ "$got" = "$2" ]; then
        pass "naming: $3 -> $got"
    else
        fail "naming: $3: expected '$2', got '$got' (exit $st)"
    fi
}
name_case '# Notes: 1/2 *draft*' 'Notes 1 2 draft' 'unsafe characters and emphasis become spaces'
name_case '   \n\n  Hello world  \nmore' 'Hello world' 'first non-blank line, trimmed'
name_case '#' 'Untitled' 'only markers'
name_case '- [ ] Buy milk' 'Buy milk' 'task list markers'
name_case '.hidden' 'hidden' 'leading dots'
name_case '' '-' 'empty text'
name_case '   \n  ' '-' 'whitespace-only text'
name_case ' \n\t\n' '-' 'whitespace and tabs'
name_case "$(printf 'abcdefghi %.0s' 1 2 3 4 5 6 7 8)" 'abcdefghi abcdefghi abcdefghi' 'long line cuts at a word boundary'
name_case "$(printf 'a%.0s' $(seq 80))" "$(printf 'a%.0s' $(seq 32))" 'long line without a boundary cuts hard at 32'
name_case "$(printf '👍🏽%.0s' $(seq 70))" "$(printf '👍🏽%.0s' $(seq 25))" 'emoji never split; 200-byte cap'
name_case 'The birds came early this year. They sat on the wire and waited for the frost.' 'The birds came early this year' 'sentence drops its period'
name_case 'Notes for today.' 'Notes for today' 'trailing period'
name_case 'Wait...' 'Wait' 'trailing dots'
name_case '![](images/image.png)\nTrip notes\n' 'Trip notes' 'image-only first line skipped'
name_case '  ![shot](images/a.png) ![](images/b.png)  \n\n# Packing list' 'Packing list' 'several image-only lines skipped'
name_case '![](images/image.png) Trip notes' 'Trip notes' 'images on the line drop out'
name_case '# See [the docs](https://example.com/a?b) today' 'See the docs today' 'link text names the note'
name_case '- [Packing](notes.md)' 'Packing' 'list link'
name_case '![](images/image.png)\n' 'Untitled' 'images-only document'
name_case '![](images/a.png)\r\n\r\n![x](images/b.png)\r\n' 'Untitled' 'images-only CRLF document'

# uniqueFileName: compared ignoring case (testUniqueFileNameIgnoresCase).
mkdir -p "$tmp/unique" && : > "$tmp/unique/notes.md" && : > "$tmp/unique/Notes 2.md"
out=$(LINEFORM_FOLDER="$tmp/unique" HOME="$tmp/home" PATH="$sandbox_path" LINEFORM_TEST_OPEN_LOG="$log" \
    sh "$script" new "Notes" 2>/dev/null)
expect '[ "$(basename "$out")" = "Notes 3.md" ] && [ ! -s "$tmp/unique/notes.md" ]' "naming: unique name ignores case (notes.md, Notes 2.md -> Notes 3.md)"

out=$(run folder 2>&1)
expect '[ "$out" = "$notes" ]' "folder prints \$LINEFORM_FOLDER"
out=$(HOME="$tmp/home" PATH="$stubs:$PATH" LINEFORM_TEST_OPEN_LOG="$log" sh -c 'unset LINEFORM_FOLDER; sh "$1" folder' _ "$script" 2>&1)
expect '[ "$out" = "$tmp/home/Documents/Lineform" ] && [ -d "$out" ]' "folder falls back to ~/Documents/Lineform and creates it"

: > "$log"
run "$notes/Hello world.md" "$notes/From stdin.md" >/dev/null 2>&1; status=$?
expect '[ "$status" -eq 0 ] && grep -Fqx -- "-b com.lineform.app $notes/Hello world.md $notes/From stdin.md" "$log"' "lineform FILE... opens the files"

: > "$log"
run frobnicate >/dev/null 2>&1; status=$?
expect '[ "$status" -ne 0 ] && [ ! -s "$log" ]' "an unknown command exits non-zero and opens nothing"
run "$tmp/missing.md" >/dev/null 2>&1; status=$?
expect '[ "$status" -ne 0 ] && [ ! -s "$log" ]' "a missing file exits non-zero and opens nothing"
run new < /dev/null >/dev/null 2>&1; status=$?
expect '[ "$status" -ne 0 ]' "new with empty input exits non-zero"

mkdir -p "$tmp/readonly" && chmod 555 "$tmp/readonly"
LINEFORM_FOLDER="$tmp/readonly" HOME="$tmp/home" PATH="$stubs:$PATH" LINEFORM_TEST_OPEN_LOG="$log" \
    sh "$script" new "# Cannot write" >/dev/null 2>&1; status=$?
expect '[ "$status" -ne 0 ] && [ ! -s "$log" ]' "a failed write exits non-zero and opens nothing"

# watch: one open per burst of writes, nothing for excluded folders or other files, clean exit.
# Run once polling (no fswatch on PATH) and once through a stub fswatch fed by hand.
mkdir -p "$stubs-fswatch" && cp "$stubs/open" "$stubs/mdfind" "$stubs-fswatch/"
cat > "$stubs-fswatch/fswatch" <<'EOF'
#!/bin/sh
exec tail -n 0 -f "$LINEFORM_TEST_FSWATCH_FEED"
EOF
chmod +x "$stubs-fswatch/fswatch"

watch_case() { # mode: poll | fswatch
    mode=$1
    project="$tmp/project-$mode"
    mkdir -p "$project/docs" "$project/node_modules" "$project/.git" "$project/.hidden" \
        "$project/DerivedData" "$tmp/wtmp-$mode"
    project=$(cd "$project" && pwd -P)
    feed="$tmp/feed-$mode"
    : > "$feed"
    : > "$log"
    if [ "$mode" = fswatch ]; then wpath="$stubs-fswatch:/usr/bin:/bin:/usr/sbin:/sbin"; else wpath="$sandbox_path"; fi
    HOME="$tmp/home" PATH="$wpath" LINEFORM_TEST_OPEN_LOG="$log" LINEFORM_TEST_FSWATCH_FEED="$feed" \
        TMPDIR="$tmp/wtmp-$mode" sh "$script" watch "$project" 2>/dev/null &
    wpid=$!
    sleep 2
    touched() { for p in "$@"; do printf '%s\n' "$project/$p" >> "$feed"; done; }
    # A burst: three writes over ~0.6 s.
    printf '# One\n' > "$project/docs/a.md"; touched docs/a.md
    sleep 0.3; printf 'more\n' >> "$project/docs/a.md"; touched docs/a.md
    sleep 0.3; printf 'more\n' >> "$project/docs/a.md"; touched docs/a.md
    for p in node_modules/n.md .git/g.md .hidden/h.md DerivedData/d.md docs/code.js docs/.secret.md; do
        printf 'x\n' > "$project/$p"; touched "$p"
    done
    sleep 3.5
    expect '[ "$(grep -c "/docs/a.md$" "$log")" -eq 1 ] && [ "$(wc -l < "$log" | tr -d " ")" -eq 1 ]' \
        "watch ($mode): a burst of writes opens the file once; excluded folders and other files are ignored"
    printf 'again\n' >> "$project/docs/a.md"; touched docs/a.md
    printf 'text\n' > "$project/docs/b.txt"; touched docs/b.txt
    sleep 3.5
    expect '[ "$(grep -c "/docs/a.md$" "$log")" -eq 2 ] && [ "$(grep -c "/docs/b.txt$" "$log")" -eq 1 ]' \
        "watch ($mode): a later change opens it again; a new .txt file opens"
    expect 'grep -Fqx -- "-b com.lineform.app $project/docs/a.md" "$log"' "watch ($mode): opens with open -b com.lineform.app"
    kill -TERM "$wpid" 2>/dev/null
    wait "$wpid"; st=$?
    expect '[ "$st" -eq 0 ] && [ -z "$(ls -A "$tmp/wtmp-$mode")" ]' "watch ($mode): stopping exits 0 and removes its temporary files"
}
watch_case poll
watch_case fswatch

# recent: what changed since the last run, each file once; first run looks back 10 seconds.
proj="$tmp/recent"
mkdir -p "$proj/docs" "$proj/node_modules" "$proj/.git" "$proj/.hidden" "$tmp/rtmp"
proj=$(cd "$proj" && pwd -P)
printf 'old\n' > "$proj/docs/old.md"
touch -t "$(date -v-30S +%Y%m%d%H%M.%S)" "$proj/docs/old.md"
printf 'new\n' > "$proj/docs/new.md"
: > "$log"
out=$(TMPDIR="$tmp/rtmp" run recent "$proj"); status=$?
expect '[ "$status" -eq 0 ] && [ -z "$out" ] && [ "$(wc -l < "$log" | tr -d " ")" -eq 1 ] && grep -Fqx -- "-b com.lineform.app $proj/docs/new.md" "$log"' \
    "recent (first run): opens only what changed in the last 10 seconds, prints nothing"
expect '[ -f "$proj/.git/lineform-recent.stamp" ]' "recent keeps its stamp in DIR/.git"
: > "$log"
TMPDIR="$tmp/rtmp" run recent "$proj" >/dev/null 2>&1
expect '[ ! -s "$log" ]' "recent: nothing changed, nothing opened"
printf 'more\n' >> "$proj/docs/new.md"
for p in node_modules/n.md .git/g.md .hidden/h.md docs/c.js; do printf 'x\n' > "$proj/$p"; done
TMPDIR="$tmp/rtmp" run recent "$proj" >/dev/null 2>&1
expect '[ "$(wc -l < "$log" | tr -d " ")" -eq 1 ] && grep -Fqx -- "-b com.lineform.app $proj/docs/new.md" "$log"' \
    "recent: opens the changed file once and skips excluded folders and other files"
: > "$log"
TMPDIR="$tmp/rtmp" run recent "$proj" --since-stamp "$tmp/custom.stamp" >/dev/null 2>&1; status=$?
expect '[ "$status" -eq 0 ] && [ -f "$tmp/custom.stamp" ] && grep -Fqx -- "-b com.lineform.app $proj/docs/new.md" "$log"' \
    "recent --since-stamp FILE uses that stamp (first run: last 10 seconds)"
run recent "$tmp/no-such-folder" >/dev/null 2>&1; status=$?
expect '[ "$status" -ne 0 ]' "recent on a missing folder exits non-zero"

# lineform-hook with each agent's documented payload, with and without the command installed.
hook="$skill_dir/bin/lineform-hook"
mkdir -p "$tmp/hookhome-with/.local/bin" "$tmp/hookhome-without" "$tmp/htmp"
cp "$script" "$tmp/hookhome-with/.local/bin/lineform"
hook_case() { # agent, payload (CWD is replaced by the project), with|without, extra env (Devin)
    hp="$tmp/hook-$1-$3"
    mkdir -p "$hp/docs" "$hp/node_modules"
    hp=$(cd "$hp" && pwd -P)
    printf '# Plan\n' > "$hp/docs/plan.md"
    printf 'x\n' > "$hp/node_modules/skip.md"
    payload=$(printf '%s' "$2" | sed "s#CWD#$hp#g")
    : > "$log"
    hout=$(cd "$tmp" && printf '%s' "$payload" | env HOME="$tmp/hookhome-$3" PATH="$sandbox_path" \
        LINEFORM_TEST_OPEN_LOG="$log" TMPDIR="$tmp/htmp" ${4:+DEVIN_PROJECT_DIR="$hp"} sh "$hook"); hst=$?
    expect '[ "$hst" -eq 0 ] && [ -z "$hout" ] && [ "$(wc -l < "$log" | tr -d " ")" -eq 1 ] && grep -q "docs/plan.md$" "$log"' \
        "lineform-hook ($1 payload, $3 the command): opens the changed note once, prints nothing"
}
codex_payload='{"session_id":"s","transcript_path":null,"cwd":"CWD","hook_event_name":"PostToolUse","model":"m","turn_id":"t","tool_name":"apply_patch","tool_use_id":"u","tool_input":{"command":"*** Begin Patch"},"tool_response":{}}'
copilot_payload='{"sessionId":"s","timestamp":1764547200000,"cwd":"CWD","toolName":"edit","toolArgs":{},"toolResult":{"resultType":"success","textResultForLlm":"ok"}}'
devin_payload='{"hook_event_name":"PostToolUse","session_id":"s","prompt_id":"p","tool_name":"edit","tool_input":{},"tool_response":{"success":true,"output":"","error":null}}'
for mode in with without; do
    hook_case codex "$codex_payload" "$mode"
    hook_case copilot "$copilot_payload" "$mode"
    hook_case devin "$devin_payload" "$mode" devin
done

run watch "$tmp/no-such-folder" >/dev/null 2>&1; status=$?
expect '[ "$status" -ne 0 ]' "watch on a missing folder exits non-zero"

if [ -d /Applications/Lineform.app ]; then
    printf 'skip: "not installed" test (Lineform is installed in /Applications on this Mac)\n'
else
    LINEFORM_TEST_NOT_INSTALLED=1 run new "# No app" >/dev/null 2>&1; status=$?
    expect '[ "$status" -ne 0 ] && [ ! -e "$notes/No app.md" ]' "new fails loudly, writing nothing, when Lineform is not installed"
fi

# ---------------------------------------------------------------------------------------------
if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -s sh "$script" "$skill_dir/bin/lineform-hook" "$0"; then pass "shellcheck"; else fail "shellcheck"; fi
fi

if [ "$failures" -gt 0 ]; then
    printf '\n%d check(s) failed. Update skills/lineform to match the app (and bump its version).\n' "$failures"
    exit 1
fi
printf '\nThe Lineform skill matches the app.\n'
