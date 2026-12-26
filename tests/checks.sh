#!/usr/bin/env bash
# Tests the checks themselves: each must fail on a planted example and pass without it.
#   tests/checks.sh
# The planted files stay in the temporary folder that the last line names. Credentials and
# addresses are put together here, so that this file holds none of them itself.
set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
passed=0 failed=0

check() { # name, actual, expected
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "FAIL $1: got '$2', want '$3'"; fi
}
result() { # exit code and the kinds or rules that were reported
  local out rc=0
  out=$("$@" 2>/dev/null) || rc=$?
  echo "$rc $(printf '%s\n' "$out" | sed -nE 's/^LEAK .*: (email address|home folder|IP address|internal host|id|ticket key|credential|private name): .*/\1/p' | sort -u | paste -sd, -)"
}
code() { local rc=0; "$@" >/dev/null 2>&1 || rc=$?; echo "$rc"; }

# ---- leak-scan.py
printf '# made-up names\nacme\nwidget[0-9]+\n' > "$tmp/private.txt"
scan() { "$here/leak-scan.py" --private "$tmp/private.txt" "$@"; }
planted=0
plant() { # expected kind, text
  planted=$((planted + 1))
  printf 'before\n%s\nafter\n' "$2" > "$tmp/plant-$planted.md"
  check "leak: $2" "$(result scan "$tmp/plant-$planted.md")" "1 $1"
}
clean() { printf '%s\n' "$1" > "$tmp/clean.md"; check "no leak: $1" "$(result scan "$tmp/clean.md")" "0 "; }
at=@ long=$(printf 'a1B2%.0s' 1 2 3 4 5 6 7 8 9 10)

plant "email address" "write to jane.doe${at}company.com"
plant "home folder" "see /home""/jane/notes"
plant "home folder" "see /Users""/jane/notes"
plant "IP address" "the server is 10.20.""30.40."
plant "internal host" "open build.""corp/login"
plant "internal host" "open db-1.""internal:5432"
plant "id" "cloud 01234567-89ab-""cdef-0123-456789abcdef"
plant "id" "GET /api/projects/""4711/jobs"
plant "ticket key" "fixes PROJ""-123"
plant "credential" "gh""p_$long"
plant "credential" "gl""pat-$long"
plant "credential" "AK""IAABCDEFGHIJKLMNOP"
plant "credential" "s""k-$long"
plant "credential" "Authorization: Bear""er $long"
plant "credential" "postgres:/""/admin:hunter2${at}db/app"
plant "credential" "-----BEGIN RSA PRIV""ATE KEY-----"
plant "private name" "made for Acme"
plant "private name" "runs on WIDGET42"
clean "KEY-12, AC-3, UTF-8, SHA-256, ISO-8601 and version 2.1.300"
clean "127.0.0.1, 0.0.0.0, 192.0.2.7, me@example.com, git@github.com:a/b, fixture@example.invalid"
clean "/home/user/x, /home/<user>/x, settings.local.json, http://localhost:3000, A-Z0-9, https://a.b/c@d"

echo ok > "$tmp/acme.md"
check "a private file name" "$(result scan "$tmp/acme.md")" "1 private name"
check "a credential is not printed in full" "$(scan "$tmp/plant-10.md" | grep -c "$long")" 0
check "no private list" "$(code "$here/leak-scan.py" --private "$tmp/none.txt" "$tmp/clean.md")" 2
printf '# only a comment\n' > "$tmp/empty.txt"
check "an empty private list" "$(code "$here/leak-scan.py" --private "$tmp/empty.txt" "$tmp/clean.md")" 2
check "a broken private list" "$(printf '(\n' > "$tmp/bad.txt"; code "$here/leak-scan.py" --private "$tmp/bad.txt" "$tmp/clean.md")" 2
check "a missing file" "$(code scan "$tmp/nope.md")" 2
check "a missing file beside a clean one" "$(code scan "$tmp/clean.md" "$tmp/nope.md")" 2

# A copy of the scan in a repository of its own, to read its files and commits.
repo=$tmp/repo
mkdir -p "$repo/tests" && cp "$here/leak-scan.py" "$repo/tests/"
history() { result "$repo/tests/leak-scan.py" --private "$tmp/private.txt" "$@"; }
cd "$repo" && git init -q -b main && git config user.name "Fixture" && git config user.email fixture@example.invalid
echo fine > a && git add -A && git commit -qm "First commit"
check "clean files and commits" "$(history --commits)" "0 "
echo acme > ignored.log && echo '*.log' > .gitignore && echo acme > untracked
check "an untracked file, but not an ignored one" "$("$repo/tests/leak-scan.py" --private "$tmp/private.txt" | grep -c '^LEAK')" 1
echo fine > untracked && git add -A && git commit -qm "Second commit"
echo "for acme" > a && git commit -qam "Third commit" && echo fine > a && git commit -qam "Fourth commit"
check "a leak that a later commit removed: files" "$(history)" "0 "
check "a leak that a later commit removed: commits" "$(history --commits)" "1 private name"
git checkout -q --orphan message && git commit -qm "Ask jane.doe${at}company.com" && git branch -qD main
check "a leak in a commit message" "$(history --commits)" "1 email address"
git checkout -q --orphan author && git -c user.name=Acme commit -qm "Clean message" && git branch -qD message
check "a private name as the author" "$(history --commits)" "1 private name"
git checkout -q --orphan public && git -c user.email="jane.doe${at}company.com" commit -qm "Clean message" && git branch -qD author
check "the author's own address is public" "$(history --commits)" "0 "
printf 'acme\nwidget\tdocs/w.md b\n' > "$tmp/private.txt"; mkdir docs; echo widget > docs/w.md; echo widget > b; git add -A; git commit -qm "Name it where it is allowed"
check "a name where it is allowed" "$(history --commits)" "0 "
echo acme > b; check "another name there" "$(history)" "1 private name"
echo fine > b; echo widget > docs/other.md; check "a name in another file" "$(history)" "1 private name"
rm docs/other.md; git commit -qam "A widget"; check "an allowed name in a commit message" "$(history --commits)" "1 private name"
cd "$tmp" || exit 1

# ---- originality-check.py
mkdir "$tmp/theirs" "$tmp/no-text"
cat > "$tmp/theirs/skill.md" <<'EOF'
When the kettle whistles twice before noon, the lighthouse keeper must fold every blue map
and place it under the third stair, where the cat will not find it until spring.
EOF
echo "$tmp/theirs" > "$tmp/sources.txt"
compare() { "$here/originality-check.py" --sources "$tmp/sources.txt" "$@"; }
printf 'Our own words.\n\nThe lighthouse keeper must fold every BLUE map,\nand place it: under the third stair.\n' > "$tmp/copied.md"
printf 'The keeper of the lighthouse folds maps and hides them from the cat under a stair.\n' > "$tmp/ours.md"
check "a copied paragraph" "$(code compare "$tmp/copied.md")" 1
check "where it starts" "$(compare "$tmp/copied.md" | grep -c "copied.md:3 (15 words)")" 1
check "our own wording" "$(code compare "$tmp/ours.md")" 0
check "a shorter run" "$(code compare --words 16 "$tmp/copied.md")" 0
echo "the lighthouse keeper must fold every blue map and place it under the third stair" > "$tmp/allow.txt"
check "a reviewed phrase" "$(code compare --allow "$tmp/allow.txt" "$tmp/copied.md")" 0
check "no list of sources" "$(code "$here/originality-check.py" --sources "$tmp/none.txt" "$tmp/ours.md")" 2
printf '%s\n%s\n' "$tmp/theirs" "$tmp/no-text" > "$tmp/sources-2.txt"
check "a source without text" "$(code "$here/originality-check.py" --sources "$tmp/sources-2.txt" "$tmp/ours.md")" 2

# ---- check.sh
plugin=$tmp/plugin
mkdir -p "$plugin/.claude-plugin" "$plugin/scripts" "$plugin/agents"
echo '{"name": "acme-tools"}' > "$plugin/.claude-plugin/plugin.json"
touch "$plugin/scripts/run.sh" "$plugin/agents/helper.md"
skill() { # folder, body, name, description
  mkdir -p "$plugin/skills/$1/references"
  echo "# More" > "$plugin/skills/$1/references/more.md"
  printf -- '---\nname: %s\ndescription: %s\n---\n\n%s\n' "${3-$1}" "${4-Use when testing.}" "$2" > "$plugin/skills/$1/SKILL.md"
}
form() { "$here/check.sh" skill "$plugin/skills/$1"; }
bad() { check "skill: $1" "$(form "$1" | grep -c "$2")" 1; check "skill: $1 fails" "$(code form "$1")" 1; }
# shellcheck disable=SC2016
{
  skill coder-good 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/run.sh`, read `references/more.md` and [more](references/more.md), `${CLAUDE_SKILL_DIR}/references/more.md`, then `acme-tools:helper` and `acme-tools:coder-good`. The project has a `README.md` and `docs/guide.md`.'
  check "skill: good" "$(form coder-good)" "PASS $plugin/skills/coder-good"
  skill coder-script 'Run ${CLAUDE_PLUGIN_ROOT}/scripts/gone.sh.' && bad coder-script 'gone.sh'
  skill coder-own-file 'Read ${CLAUDE_SKILL_DIR}/references/gone.md.' && bad coder-own-file 'gone.md'
  skill coder-link 'Read [this](references/gone.md).' && bad coder-link 'gone.md'
  skill coder-sibling 'Then run acme-tools:coder-gone.' && bad coder-sibling 'acme-tools:coder-gone'
  skill other 'Text.' && bad other 'does not start with coder-'
  skill coder-renamed 'Text.' coder-old && bad coder-renamed 'differs from its folder'
  skill coder-described 'Text.' coder-described 'Tests things.' && bad coder-described 'Use when'
  skill coder-asking 'Text.' coder-asking "$(printf 'Use when testing.\nallowed-tools: Read AskUserQuestion')" && bad coder-asking 'lists AskUserQuestion'
  skill coder-argument 'awk "{print $1}"' && bad coder-argument 'line 6 has a'
  skill coder-credit 'Co-Authored-''By: someone' && bad coder-credit 'banned text'
  skill coder-long "$(yes line | head -500)" && bad coder-long 'at most 500'
}
agent() { # file name, body, name, description
  printf -- '---\nname: %s\ndescription: %s\n---\n\n%s\n' "${3-$1}" "${4-Does one thing.}" "$2" > "$plugin/agents/$1.md"
  "$here/check.sh" agent "$plugin/agents/$1.md"
}
# shellcheck disable=SC2016
{
  check "agent: good" "$(agent worker 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/run.sh`.')" "PASS $plugin/agents/worker.md"
  check "agent: a missing file" "$(agent worker 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/gone.sh`.' | grep -c 'gone.sh')" 1
  check "agent: another name" "$(agent worker 'Text.' helper | grep -c 'differs from its file name')" 1
  check "agent: no description" "$(agent worker 'Text.' worker '' | grep -c 'description missing')" 1
  check "agent: a credit line" "$(agent worker 'Co-Authored-''By: someone' | grep -c 'banned text')" 1
}
headings='Lanes|Bases|Run folder|Stages|Review|Ship and merge|Done transition|Pre-approvable writes|Hard stops|Gate answers|House rules'
printf '%s\n' "$headings" | tr '|' '\n' | sed 's/^/## /' > "$tmp/profile.md"
check "profile: good" "$(code "$here/check.sh" profile "$tmp/profile.md")" 0
sed '/Hard stops/d' "$tmp/profile.md" > "$tmp/profile-2.md"
check "profile: a missing heading" "$("$here/check.sh" profile "$tmp/profile-2.md" | grep -c 'missing: Hard stops')" 1

# ---- fixtures
"$here/fixtures/make-repo.sh" "$tmp/calc" >/dev/null
check "fixture repository passes its tests" "$(cd "$tmp/calc" && code python3 -B -m unittest)" 0
check "fixture repository is clean" "$(git -C "$tmp/calc" status --porcelain)" ""
for kind in planted --clean; do
  # shellcheck disable=SC2086
  "$here/fixtures/make-run-folder.sh" ${kind#planted} "$tmp/run$kind" >/dev/null
  cd "$tmp/run$kind/ledger" || exit 1
  check "run fixture $kind passes its tests and its unused check" "$(code python3 -B -m unittest) $(code python3 -B tools/check_docs.py)" "0 0"
  check "run fixture $kind is clean" "$(git status --porcelain)" ""
done
check "run fixture: places without an encoding" "$(grep -rcE '(open|_text)\(' "$tmp/runplanted/ledger/ledger" --include=*.py | grep -c ':[1-9]') $(grep -rE '(open|_text)\(' "$tmp/runplanted/ledger/ledger" --include=*.py | grep -vc encoding)" "5 2"
cd "$tmp/runplanted/ledger" && git checkout -q --detach A-export-entries-as-csv~1
check "run fixture: the unused check sees the mistake" "$(python3 -B tools/check_docs.py)" "docs/reports.md does not list csv_export"
cd "$tmp" || exit 1

for kind in wrong works flaky slow; do
  "$here/fixtures/make-bug-repo.sh" "$kind" "$tmp/$kind" >/dev/null
  check "bug repository passes its tests: $kind" "$(cd "$tmp/$kind" && code python3 -B -m unittest)" 0
  check "bug repository is clean: $kind" "$(git -C "$tmp/$kind" status --porcelain)" ""
done
for kind in python angular; do
  "$here/fixtures/make-audit-repo.sh" "$kind" "$tmp/audit-$kind" >/dev/null
  check "audit repository is clean: $kind" "$(git -C "$tmp/audit-$kind" status --porcelain)" ""
  check "audit repository does not say what is planted: $kind" "$(grep -rliE 'planted|defect|audit|bug|fixme|todo' "$tmp/audit-$kind" --exclude-dir=.git)" ""
done
check "audit repository passes its tests" "$(cd "$tmp/audit-python" && code python3 -B -m unittest)" 0
check "audit repository: one mistake in five places" "$(grep -rhoF 'date.today()' "$tmp/audit-python/toolshed" | wc -l | tr -d ' ')" 5
check "audit repository: not over an existing one" "$(code "$here/fixtures/make-audit-repo.sh" python "$tmp/audit-python") $(code "$here/fixtures/make-audit-repo.sh" perl "$tmp/perl")" "1 2"
booking() { (cd "$1" && python3 -B -m ferry examples/monday.csv | sed -n 's/^3 Harbour School: //p'); }
check "bug repository: the bug, no bug" "$(booking "$tmp/wrong") $(booking "$tmp/works")" "128.00 138.00"
git -C "$tmp/wrong" checkout -q v1.0
check "bug repository: the old version worked" "$(booking "$tmp/wrong")" 138.00

echo "$passed passed, $failed failed ($tmp)"
[ "$failed" -eq 0 ]
