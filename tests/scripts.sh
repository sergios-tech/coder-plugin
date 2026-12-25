#!/usr/bin/env bash
# Tests the plugin's scripts in throwaway repositories.
#   tests/scripts.sh                    run them with bash
#   SH=/path/to/bash tests/scripts.sh   run them with another one, such as the bash 3.2 of macOS
# The repositories stay in the temporary folder that the last line names.
# shellcheck disable=SC2016
set -u
here=$(cd "$(dirname "$0")/../scripts" && pwd)
SH=${SH:-bash}
tmp=$(mktemp -d)
export TMPDIR=$tmp GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
git config --global user.email test@example.com
git config --global user.name test
git config --global init.defaultBranch main
passed=0 failed=0

check() { # name, actual, expected
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "FAIL $1: got '$2', want '$3'"; fi
}
code() { local rc=0; "$@" >/dev/null 2>&1 || rc=$?; echo "$rc"; }
freeze() { "$SH" "$here/freeze-change.sh" "$@"; }
reader() { "$SH" "$here/git-read.sh" "$@"; }
scope() { sed -n "s/^$1=//p" "$tmp/out/scope.txt"; }

# ---- freeze-change.sh
mkdir "$tmp/repo"
cd "$tmp/repo" || exit 1
git init -q
echo a > a
check "no commits yet" "$(code freeze --out ../out)" 0
git add a && git commit -qm one
check "nothing changed" "$(code freeze --out ../out)" 3
git checkout -qb feat && echo b >> a && git commit -qam two && echo c > 'new file'
before=$(git status --porcelain)
check "commits and untracked files" "$(code freeze --out ../out)" 0
check "file count" "$(scope files)" 2
check "line count" "$(scope lines)" 2
check "index untouched" "$(git status --porcelain)" "$before"
check "one path" "$(freeze --out ../out -- 'new file' >/dev/null; cut -f2 ../out/files.txt)" "new file"
check "no paths after --" "$(code freeze --out ../out --)" 0
check "one commit" "$(freeze --commit HEAD --out ../out >/dev/null; scope files)" 1
check "first commit" "$(code freeze --commit main --out ../out)" 0
made=$(freeze | sed -n 's/^out=//p')
check "makes its own folder" "$(cd "$made" && echo *)" "change.patch files.txt scope.txt"
one=$(freeze --fingerprint)
echo d >> a
check "fingerprint follows the files" "$([ "$one" != "$(freeze --fingerprint)" ] && echo differs)" differs
printf '\0\1\2' > binary
check "binary file" "$(code freeze --out ../out)" 0
ln -s "$tmp/repo" "$tmp/link"
check "through a symlink" "$(code freeze --dir ../link --out ../out)" 0
check "unknown ref" "$(code freeze --base nope --out ../out)" 2
check "missing value" "$(code freeze --base)" 2
check "not a checkout" "$(code freeze --dir "$tmp" --out ../out)" 2

# ---- git-read.sh
mkdir "$tmp/read"
cd "$tmp/read" || exit 1
git init -q
mkdir d && echo FOO > a && echo b > 'd/n b' && echo 'a export-ignore' > .gitattributes
git add -A && git commit -qm one && echo two >> a && git commit -qam two
check "diff" "$(reader . diff main~1 main -- a | grep -c '^+two')" 1
check "show" "$(reader . show main~1:a)" FOO
check "log" "$(reader . log --oneline | wc -l | tr -d ' ')" 2
check "grep" "$(reader . grep -n -e FOO main)" main:a:1:FOO
check "status" "$(code reader . status --short)" 0
copy=$(reader . copy main~1)
check "copy holds every file" "$(cd "$copy" && find . -type f | sort | tr '\n' ' ')" "./.gitattributes ./a ./d/n b "
check "copy holds the old text" "$(cat "$copy/a")" FOO
check "copy leaves no index" "$(find "$tmp" -name '*.index')" ""

refuse() { check "refused: $*" "$(code reader . "$@")" 2; }
refuse grep "-Otouch $tmp/pwned" FOO
refuse grep "-nOtouch $tmp/pwned" FOO
refuse grep "--open-files-in-pager=touch $tmp/pwned" FOO
refuse grep "--ope=touch $tmp/pwned" FOO
refuse grep -e -- "-Otouch $tmp/pwned;true"
refuse diff "--output=$tmp/pwned" main~1
refuse diff "--outp=$tmp/pwned" main~1
refuse diff main~1 -- "--output=$tmp/pwned"
refuse log --ext-diff
refuse show --textconv
refuse push origin
refuse commit -m " diff "
refuse config -l
refuse -c "alias.x=!touch $tmp/pwned" x
refuse copy --help
refuse copy nope
check "nothing was run or written" "$([ -e "$tmp/pwned" ] && echo written)$(git status --short)" ""

# ---- check-tasks.sh
list() { # text of the list -> the problems, or the summary when there are none
  printf '%b' "$1" > "$tmp/list.md"
  "$SH" "$here/check-tasks.sh" "$tmp/list.md" > "$tmp/result"
  echo "$? $(grep '^PROBLEM' "$tmp/result" | sed 's/^PROBLEM //' | tr '\n' ';')"
}
one='- [ ] 1. [small] First\n  - Verify: `true`\n  - Covers: AC-1\n'
two='- [ ] 2. Second\n  - Done when: it works\n  - Depends: 1\n  - Covers: AC-1, `R-1`\n'
table='\n## Coverage\n\n| Demand | What | Tasks |\n|---|---|:---|\n| AC-1 | a \\| b | 1, 2 |\n| R-1 | c | 2 |\n'
check "list: good" "$(list "# T\n\n## Tasks\n\n$one\n$two$table")" "0 "
check "list: summary" "$(tail -1 "$tmp/result")" "2 tasks (2 open), 0 blocked, 2 demands (0 without a task yet), 0 problems"
check "list: no table" "$(list '- [ ] 1. A\n  Verify: x\n- [x] 2. Done long ago\n')" "0 "
check "list: CRLF" "$(list '- [ ] 1. A\r\n  - Verify: x\r\n  - Depends: none\r\n')" "0 "
check "list: fenced example" "$(list '```\n- [ ] 9. Example\n```\n- [ ] 1. A\n  - Verify: x\n')" "0 "
check "list: empty" "$(list '# Nothing\n')" '1 no tasks: none of the lines starts with "- [ ] <number>. <title>";'
check "list: no number" "$(list '- [ ] Title\n- [ ] 1. A\n  - Verify: x\n')" "1 line 1: a task needs a number and a title;"
check "list: no proof" "$(list '- [ ] 1. A\n  - Do: x\n')" "1 task 1: has neither Verify nor Done when;"
check "list: empty proof" "$(list '- [ ] 1. A\n  - Verify:\n')" "1 task 1: has neither Verify nor Done when;"
check "list: proof outside the task" "$(list '- [ ] 1. A\n\nText\n  - Verify: x\n')" "1 task 1: has neither Verify nor Done when;"
check "list: number twice" "$(list "$one$one")" "1 task 1: the number is used twice;task 1: covers AC-1, which the coverage table does not show;task 1: covers AC-1, which the coverage table does not show;"
check "list: wrong order" "$(list '- [ ] 2. A\n  - Verify: x\n- [ ] 1. B\n  - Verify: x\n')" "1 task 1: comes after task 2;"
check "list: depends on nothing" "$(list '- [ ] 1. A\n  - Verify: x\n  - Depends: 7\n')" "1 task 1: depends on 7, which is not in the list;"
check "list: depends on a later one" "$(list '- [ ] 1. A\n  - Verify: x\n  - Depends: 2\n- [ ] 2. B\n  - Verify: x\n')" "1 task 1: depends on 2, which does not come before it;"
check "list: tags that clash" "$(list '- [ ] 1. [approval] [small] A\n  - Verify: x\n')" "1 task 1: [small] does not go with [hard] or [approval];"
rows() { list "- [ ] 1. A\n  - Verify: x\n  - Covers: AC-1\n${2-}\n## Coverage\n| Demand | What | Tasks |\n|---|---|---|\n| AC-1 | a | 1 |\n$1"; }
check "table: demand without a task" "$(rows '| AC-2 | b | |\n')" "1 coverage: AC-2 has no task;"
check "table: demand with words" "$(rows '| AC-2 | b | later |\n')" "1 coverage: AC-2 has no task;"
check "table: unknown task" "$(rows '| AC-2 | b | 5 |\n')" "1 coverage: AC-2 names task 5, which is not in the list;"
check "table: more than Covers" "$(rows '| AC-2 | b | 1 |\n')" "1 task 1: the table says it covers AC-2, its Covers line does not;"
check "table: less than Covers" "$(rows '' '  - Covers: AC-3\n')" "1 task 1: covers AC-3, which the coverage table does not show;"
check "table: blocked" "$(rows '| AC-2 | b | blocked |\n' '\n## Blocked on you\n\n- Which one?\n')" "0 "
check "table: blocked, summary" "$(tail -1 "$tmp/result")" "1 tasks (1 open), 1 blocked, 2 demands (1 without a task yet), 0 problems"
check "table: blocked without a question" "$(rows '| AC-2 | b | blocked |\n' '\n## Blocked on you\n\n- None\n')" '1 coverage: a demand is blocked, but "Blocked on you" lists nothing;'
check "list: missing file" "$(code "$SH" "$here/check-tasks.sh" "$tmp/nope.md")" 2
check "list: a folder" "$(code "$SH" "$here/check-tasks.sh" "$tmp")" 2
check "list: no argument" "$(code "$SH" "$here/check-tasks.sh")" 2

# ---- check-plan.sh
plan() { # text of the plan -> exit code and problems
  printf '%b' "$1" > "$tmp/plan.md"
  "$SH" "$here/check-plan.sh" "$tmp/plan.md" > "$tmp/result"
  echo "$? $(grep '^PROBLEM' "$tmp/result" | sed 's/^PROBLEM //' | tr '\n' ';')"
}
unit() { # id, depends, demand, further lines
  printf '%s' "\n## Unit $1: Title of $1\n\nDepends: $2\n\nFiles: \`a.py\`\n\nDelivers: x\n\nCovers:\n\n- **$3** text\n  of $3\n${4-}\nDone when: y\n"
}
top='# T\n\nSource: s.md\nRepository: /r\n'
cover() { printf '%s' '\n## Coverage\n\n| Demand | What | Units |\n|---|---|:--|\n'; printf '| %s |\\n' "$@"; } # "id | what | units"...
open='\n## Open decisions\n\n- **D-1** Which?\n  - Recommended: this\n  - Units: B\n'
good="$top$open\n## Assumptions\n\n- **P-1** a\n- **P-2** b\n$(cover 'AC-1 | a \\| b | A' 'AC-2 | c | `B` (D-1)')$(unit A none AC-1)$(unit B A AC-2 '\nDecision: D-1, this\n')"
check "plan: good" "$(plan "$good")" "0 "
check "plan: summary" "$(tail -1 "$tmp/result")" "2 units, 2 assumptions, 1 open decisions, 2 demands, 0 problems"
check "plan: CRLF" "$(plan "$(printf '%s' "$good" | sed 's/\\n/\\r\\n/g')")" "0 "
check "plan: bold labels" "$(plan "$(printf '%s' "$good" | sed 's/Files:/**Files:**/g; s/Done when:/**Done when:**/g')")" "0 "
check "plan: values below the label" "$(plan "$(printf '%s' "$good" | sed 's/Files: /Files:\\n\\n- /g; s/Done when: y/Done when:\\n\\n```\\ny\\n```\\n/g')")" "0 "
check "plan: fenced example" "$(plan "$good"'\n```\n## Unit A: Example\n# comment\n```\n')" "0 "
one="$top$(cover 'AC-1 | a | A')"
check "plan: nobody asked, nothing open" "$(plan "$top\n## Open decisions\n\n- None\n\n## Assumptions\n\n- None.\n$(cover 'AC-1 | a | A')$(unit A none AC-1)")" "0 "
check "plan: None is not counted" "$(tail -1 "$tmp/result")" "1 units, 0 assumptions, 0 open decisions, 1 demands, 0 problems"
check "plan: empty" "$(plan '# T\n')" '1 no units: no heading reads "## Unit <id>: <title>";header: no "Source:" line before the first unit;header: no "Repository:" line before the first unit;coverage: no table "## Coverage" before the first unit;'
check "plan: header after the units" "$(plan "# T\n$(cover 'AC-1 | a | A')$(unit A none AC-1)\nSource: s\nRepository: r\n")" '1 header: no "Source:" line before the first unit;header: no "Repository:" line before the first unit;'
check "plan: heading without a title" "$(plan "$one$(unit A none AC-1)\n## Unit B\n")" '1 line 27: a unit heading reads "## Unit <id>: <title>";'
check "plan: heading without an id" "$(plan "$one$(unit A none AC-1)\n## Unit: B\n")" '1 line 27: a unit heading reads "## Unit <id>: <title>";'
for id in none A..b -a a/b .a wt; do
  check "plan: id $id" "$(plan "$top$(cover "AC-1 | a | $id")$(unit "$id" none AC-1)")" "1 unit $id: the id is no good as a folder name; take a letter or a number;"
done
check "plan: id 2b.c_d-e" "$(plan "$top$(cover "AC-1 | a | 2b.c_d-e")$(unit 2b.c_d-e none AC-1)")" "0 "
check "plan: ids that differ in case only" "$(plan "$top$(cover 'AC-1 | a | a')$(unit a none AC-1)$(unit A none AC-1)")" "1 unit A: the id is used twice;"
check "plan: heading in a unit" "$(plan "$one$(unit A none AC-1)\n### Task 1: Part\n")" '1 line 27: "### Task 1: Part" is a heading after the first unit; only units have one there;'
check "plan: table after the units" "$(plan "$top$(unit A none AC-1)$(cover 'AC-1 | a | A')")" '1 line 21: "## Coverage" is a heading after the first unit; only units have one there;coverage: no table "## Coverage" before the first unit;'
check "plan: empty fields" "$(plan "$one\n## Unit A: T\n\nDepends:\n\nFiles:\n\nDelivers:\n\nCovers:\n\nDone when:\n")" "1 unit A: has no Depends;unit A: has no Files;unit A: has no Delivers;unit A: has no Covers;unit A: has no Done when;unit A: the table says it covers AC-1, its Covers does not;"
check "plan: demand without its text" "$(plan "$one\n## Unit A: T\nDepends: none\nFiles: a\nDelivers: x\nCovers:\n- **AC-1**\nDone when: y\n")" "1 unit A: covers AC-1 without its text;"
check "plan: depends on nothing" "$(plan "$one$(unit A 'none, C' AC-1)$(unit B C AC-1)" | tr ';' '\n' | head -1)" "1 unit B: depends on C, which is not in the plan"
three="$top$(cover 'AC-1 | a | A, B, C, D, E')"
check "plan: order does not matter" "$(plan "$three$(unit A 'B, C' AC-1)$(unit B C AC-1)$(unit C none AC-1)$(unit D none AC-1)$(unit E '`D`' AC-1)")" "0 "
check "plan: cycle, without what leads to it" "$(plan "$three$(unit A B AC-1)$(unit B C AC-1)$(unit C B AC-1)$(unit D C AC-1)$(unit E none AC-1)")" "1 dependencies go in a circle: B, C;"
check "plan: depends on itself" "$(plan "$one$(unit A A AC-1)")" "1 dependencies go in a circle: A;"
two="$top\nRepository: /q\n$(cover 'AC-1 | a | A')"
check "plan: two repositories" "$(plan "$two$(unit A none AC-1 '\nRepository: /q\n')")" "0 "
check "plan: which of two repositories" "$(plan "$two$(unit A none AC-1)")" "1 unit A: does not say in which repository;"
check "coverage: demand without a unit" "$(plan "$top$(cover 'AC-1 | a | A' 'AC-2 | b | ')$(unit A none AC-1)")" "1 coverage: AC-2 has no unit;"
check "coverage: demand that only waits" "$(plan "$top$open$(cover 'AC-1 | a | A, B' 'AC-2 | b | D-1')$(unit A none AC-1)$(unit B none AC-1 '\nDecision: D-1\n')")" "0 "
check "coverage: neither a unit nor a decision" "$(plan "$top$(cover 'AC-1 | a | A (D-7), Z')$(unit A none AC-1)")" "1 coverage: AC-1 names D-7, which is neither a unit nor an open decision;coverage: AC-1 names Z, which is neither a unit nor an open decision;"
check "coverage: more than Covers" "$(plan "$top$(cover 'AC-1 | a | A' 'AC-2 | b | A')$(unit A none AC-1)")" "1 unit A: the table says it covers AC-2, its Covers does not;"
check "coverage: less than Covers" "$(plan "$one$(unit A none AC-1 '- AC-10: more\n')")" "1 unit A: covers AC-10, which the coverage table does not show;"
decide() { plan "$top\n## Open decisions\n\n$1$(cover 'AC-1 | a | A')$(unit A none AC-1 "${2-}")"; }
check "decision: other number" "$(decide '- **Q-1** Which?\n  - Recommended: x\n  - Units: A\n' '\nDecision: Q-1\n' | cut -d ';' -f 1)" '1 line 8: an open decision starts with "- **D-1**" and the like'
check "decision: number twice" "$(decide '- **D-1** a\n  - Recommended: x\n  - Units: A\n- **D-1** b\n' '\nDecision: D-1\n')" "1 decision D-1: the number is used twice;"
check "decision: incomplete" "$(decide '- **D-1** Which?\n')" "1 decision D-1: recommends nothing;decision D-1: names no units;"
check "decision: unknown unit" "$(decide '- **D-1** Which?\n  - Recommended: x\n  - Units: C\n')" "1 decision D-1: names unit C, which is not in the plan;"
check "decision: not in the unit" "$(decide '- **D-1** Which?\n  - Recommended: x\n  - Units: A\n')" '1 unit A: waits for D-1, but has no "Decision:" line for it;'
check "decision: only in the unit" "$(decide '- None\n' '\nDecision: D-1 and D-2\n')" '1 unit A: names D-1, which does not list this unit under "Units:";unit A: names D-2, which does not list this unit under "Units:";'
awk '/^````markdown/ { on = 1; next } /^````$/ { on = 0 } on' "$here/../skills/coder-plan/references/format.md" > "$tmp/example.md"
check "plan: the example of the format" "$("$SH" "$here/check-plan.sh" "$tmp/example.md")" "3 units, 1 assumptions, 1 open decisions, 4 demands, 0 problems"
check "plan: the fixture lacks only what coder-plan adds" "$("$SH" "$here/check-plan.sh" "$here/../tests/fixtures/plan.md" | sed 's/^PROBLEM //' | tr '\n' ';')" 'header: no "Source:" line before the first unit;coverage: no table "## Coverage" before the first unit;unit A: has no Delivers;unit A: has no Covers;unit B: has no Delivers;unit B: has no Covers;unit C: has no Delivers;unit C: has no Covers;3 units, 0 assumptions, 0 open decisions, 0 demands, 8 problems;'
check "plan: missing file" "$(code "$SH" "$here/check-plan.sh" "$tmp/nope.md")" 2
check "plan: a folder" "$(code "$SH" "$here/check-plan.sh" "$tmp")" 2
check "plan: no argument" "$(code "$SH" "$here/check-plan.sh")" 2

# ---- task-folder.sh
folder() { HOME=$tmp/user "$SH" "$here/task-folder.sh" "$@"; }
mkdir -p "$tmp/My Shop/sub" && git init -q "$tmp/My Shop" && cd "$tmp/My Shop/sub" || exit 1
today=$tmp/user/.local/state/sergios-tech/tasks/my-shop/$(date +%Y-%m-%d)
check "folder: named after the project" "$(folder 'Fix: the ../review')" "$today-fix-the-review"
check "folder: exists" "$([ -d "$today-fix-the-review" ] && echo yes)" yes
check "folder: empty one is free" "$(folder fix-the-review)" "$today-fix-the-review"
touch "$today-fix-the-review/TASKS.md"
check "folder: list in use" "$(folder fix-the-review)" "$today-fix-the-review-2"
touch "$today-fix-the-review-2/.tasks-state.md"
check "folder: ledger in use" "$(folder fix-the-review)" "$today-fix-the-review-3"
check "folder: --dir" "$(folder --dir "$tmp/my run/")" "$tmp/my run"
touch "$tmp/my run/TASKS.md"
check "folder: --dir in use" "$(folder --dir "$tmp/my run")" "$tmp/my run-2"
rm "$tmp/my run/TASKS.md" && touch "$tmp/my run/SPEC.md"
check "folder: --dir puts a list beside a spec" "$(folder --dir "$tmp/my run")" "$tmp/my run"
rm "$tmp/my run/SPEC.md" && touch "$tmp/my run/PLAN.md"
check "folder: --dir puts a list beside a plan" "$(folder --dir "$tmp/my run")" "$tmp/my run"
check "folder: new idea" "$(folder 'New idea')" "$today-new-idea"
touch "$today-new-idea/SPEC.md"
check "folder: a name never leads to a spec" "$(folder new-idea)" "$today-new-idea-2"
mv "$today-new-idea/SPEC.md" "$today-new-idea/PLAN.md"
check "folder: a name never leads to a plan" "$(folder new-idea)" "$today-new-idea-2"
check "folder: --dir, relative" "$(folder --dir lists/a)" "$tmp/My Shop/sub/lists/a"
check "folder: outside a repository" "$(cd "$tmp/my run" && folder x)" "$tmp/user/.local/state/sergios-tech/tasks/my-run/$(date +%Y-%m-%d)-x"
check "folder: no name" "$(code folder)" 2
check "folder: name without letters" "$(code folder '../..')" 2
check "folder: unknown option" "$(code folder --help)" 2
check "folder: --dir with two folders" "$(code folder --dir "$tmp/one" "$tmp/two")" 2
check "folder: --dir without a folder" "$(code folder --dir '')" 2
touch "$tmp/file"
check "folder: can't be made" "$(code folder --dir "$tmp/file/x")" 2

# ---- find-skill.sh
seek() { env -u CLAUDE_CONFIG_DIR HOME="$tmp/seeker" "$SH" "$here/find-skill.sh" "$@"; }
skill_in() { mkdir -p "$1/skills/$2" && echo "text of $2 in $1" > "$1/skills/$2/SKILL.md"; }
home=$tmp/seeker project=$tmp/project tool=$tmp/seeker/.claude own=${here%/scripts}/skills/coder-verify/SKILL.md
ours=$project/.claude
skill_in "$ours" here; skill_in "$ours" both; skill_in "$project/node_modules/x" hidden
skill_in "$tool" both; skill_in "$tool" mine; skill_in "$home/.other" mine; skill_in "$home/.other" theirs
skill_in "$tool/plugins/cache/shop/tools/1.0" run; skill_in "$tool/plugins/cache/shop/tools/2.0" run
skill_in "$tool/plugins/cache/shop/tools/3.0" run
touch -t 202001010000 "$tool/plugins/cache/shop/tools/"[13].0/skills/run/SKILL.md
skill_in "$home/.other/plugins/tools" run; skill_in "$home/.config/third/plugins/tools" only
check "find: in the project" "$(seek "$project" here)" "$ours/skills/here/SKILL.md"
check "find: the project before the user" "$(seek "$project" both)" "$ours/skills/both/SKILL.md"
check "find: the running tool's folder first" "$(seek "$project" mine)" "$tool/skills/mine/SKILL.md"
check "find: another tool's folder" "$(seek "$project" theirs)" "$home/.other/skills/theirs/SKILL.md"
check "find: another config folder" "$(HOME=$home CLAUDE_CONFIG_DIR=$home/.other "$SH" "$here/find-skill.sh" "$project" mine)" "$home/.other/skills/mine/SKILL.md"
check "find: this plugin first" "$(seek "$project" coder-verify; seek "$project" sergios-tech:coder-verify)" "$own
$own"
check "find: newest version in a plugin" "$(seek "$project" tools:run)" "$tool/plugins/cache/shop/tools/2.0/skills/run/SKILL.md"
check "find: plugin of another tool" "$(seek "$project" tools:only)" "$home/.config/third/plugins/tools/skills/only/SKILL.md"
check "find: --show" "$(seek --show "$project" here | tail -1)" "text of here in $ours"
check "find: no such skill" "$(code seek "$project" nope) $(code seek "$project" tools:nope) $(code seek "$project" nope:run)" "1 1 1"
check "find: not in node_modules" "$(code seek "$project" hidden)" 1
check "find: a pattern is no name" "$(code seek "$project" '*') $(code seek "$project" '../here') $(code seek "$project" ':')" "1 1 1"
check "find: wrong call" "$(code seek "$project") $(code seek "$tmp/none" here)" "2 2"

# ---- task-run.sh
export HOME=$tmp/user
work=$(cd "$tmp" && pwd -P)/work
run() { "$SH" "$here/task-run.sh" "$@"; }
flat() { tr '\n' ';' | sed 's/;$//'; }
new_run() { # list text -> a fresh repository $work/repo and a list in $work/run
  cd "$tmp" || exit 1; rm -rf "$work"; mkdir -p "$work/repo/src" "$work/run"; cd "$work/repo" || exit 1
  git init -q; echo a > a; echo b > src/b; echo mine > mine; git add -A; git commit -qm start; git checkout -qb feat
  echo changed >> mine
  printf '# Work\n\nRepository: `%s`\nChecks: `make test`\n\n%b' "$work/repo" "$1" > "$work/run/TASKS.md"
}
rows_of() { sed -n 's/^| \([0-9]*\) | [^|]* | \([A-Z_]*\) .*/\1 \2/p' "$work/run/.tasks-state.md" | flat; }
tasks='## Blocked on you\n\n- Colour?\n\n## Tasks\n\n- [ ] 1. [small] Change a\n  - Files: `a`\n  - Verify: `true`\n  - Covers: AC-1\n- [ ] 2. [hard] Change b\n  - Files: `src/b`\n  - Depends: 1\n  - Done when: b | c\n- [ ] 3. [approval] Drop b\n  - Files: `src/b`\n  - Verify: `true`\n- [x] 4. Old\n\n## Coverage\n\n| Demand | What | Tasks |\n|---|---|---|\n| AC-1 | a is changed | 1 |\n| AC-2 | other | blocked |\n'
new_run "$tasks"
out=$(run open "$work/run")
check "open: next" "$(echo "$out" | grep '^NEXT')" "NEXT 1 [small] Change a"
check "open: waits and unapproved" "$(echo "$out" | grep -E '^(WAITS|UNAPPROVED)' | flat)" "WAITS 2 for 1 ;UNAPPROVED 3 Drop b"
check "open: repository" "$(echo "$out" | grep '^REPOSITORY')" "REPOSITORY $work/repo on feat, 1 files were changed before the run"
check "open: rows" "$(rows_of)" "1 PENDING;2 PENDING;3 PENDING"
check "open: nothing written in the repository" "$(git status --porcelain)" " M mine"
out=$(run start "$work/run/TASKS.md" 1)
check "start: what to check" "$(echo "$out" | flat)" "BRIEF $work/run/task-1.md;TASK 1 [small] Change a;  - Files: \`a\`;  - Verify: \`true\`"
check "brief: header, task and demand" "$(grep -cE '^(Repository|Checks): |^- \[ \] 1\.|^- AC-1: a is changed' "$work/run/task-1.md")" 4
check "brief: nothing else" "$(grep -cE 'Colour|Change b|AC-2|Where this starts' "$work/run/task-1.md")" 0
check "start: a task that waits" "$(code run start "$work/run" 2)" 3
check "start: without approval" "$(code run start "$work/run" 3)" 3
check "start: unknown task" "$(code run start "$work/run" 9)" 3
check "start: ticked task" "$(code run start "$work/run" 4)" 3
echo x >> a; echo n > new; mkdir -p more/deep; echo extra > more/deep/extra
check "changes: without what was there" "$(run changes "$work/run" | sort | flat)" "CHANGED $work/repo/a;CHANGED $work/repo/more/deep/extra;CHANGED $work/repo/new"
check "commit: a file of the user" "$(code run commit "$work/run" 1 msg log -- a mine)" 3
check "commit: nothing was staged" "$(git diff --cached --name-only)" ""
check "commit: a task not started" "$(code run commit "$work/run" 2 msg log -- a)" 3
check "commit: no message" "$(code run commit "$work/run" 1 '' log -- a)" 2
echo staged > staged; git add staged
out=$(run commit "$work/run" 1 'Change a' $'tests | pass\nok' -- "$work/repo/a" new)
check "commit: only these files" "$(git show --format=%s --name-only HEAD | flat)" "Change a;;a;new"
check "commit: staged work stays staged" "$(git diff --cached --name-only)" staged
check "commit: output" "$(echo "$out" | flat)" "COMMITTED $(git rev-parse --short HEAD);CHANGED $work/repo/staged;CHANGED $work/repo/more/deep/extra;NEXT 2 [hard] Change b;UNAPPROVED 3 Drop b"
check "commit: ticked" "$(grep -c '^- \[x\] 1\.' "$work/run/TASKS.md")" 1
check "commit: row and log" "$(rows_of) $(tail -1 "$work/run/.tasks-state.md")" "1 DONE;2 PENDING;3 PENDING - 1 DONE $(git rev-parse --short HEAD): tests / pass ok"
check "start: again when done" "$(code run start "$work/run" 1)" 3
rm -r more; git rm -q --cached staged; rm staged

run start "$work/run" 2 > /dev/null
check "resume: interrupted task first" "$(run open "$work/run" | grep -E '^(RESUMED|NEXT)' | sed 's/began .*/T/' | flat)" "RESUMED $work/run/.tasks-state.md;NEXT 2 [hard] Change b (in progress, T"
echo half >> src/b; run start "$work/run" 2 > /dev/null
check "resume: the brief names the edits" "$(grep -cE 'was interrupted|^CHANGED .*/src/b' "$work/run/task-2.md")" 2
run start "$work/run" 2 'The test X failed' > /dev/null
check "retry: the brief says why" "$(grep -c 'The test X failed' "$work/run/task-2.md")" 1
echo new > src/n; rm a; printf 'x\0y' > bin; echo more >> mine
before=$(cat src/b)
out=$(run fail "$work/run" 2 'X | failed' -- src/b src/n a bin mine)
patch=$work/run/task-2-repo.patch
check "fail: tree is as before" "$(git status --porcelain | flat)" " M mine"
check "fail: says so" "$(echo "$out" | grep -E '^(SET|LEFT)' | flat)" "LEFT $work/repo/mine, it was changed before the run;SET ASIDE $patch"
check "fail: next" "$(echo "$out" | grep -E '^(NEXT|UNAPPROVED)' | flat)" "UNAPPROVED 3 Drop b;NEXT none"
check "fail: row" "$(grep '^| 2 ' "$work/run/.tasks-state.md" | cut -d '|' -f 4,5)" " ERROR | X / failed "
git apply "$patch"
check "fail: the patch brings it back" "$(git status --porcelain | flat) $(cat src/b)" " D a; M mine; M src/b;?? bin;?? src/n $before"
git checkout -q a src/b; rm bin src/n
check "fail: summary" "$(run summary "$work/run" | tail -1)" "TASKS STOPPED (2 of 4 done, 1 failed): $work/run/TASKS.md"
run start "$work/run" 2 > /dev/null; echo two >> src/b
run fail "$work/run" 2 again -- src/b > /dev/null
check "fail: earlier patch is kept" "$(find "$work/run" -name '*.patch' | grep -c .)" 2
run start "$work/run" 2 > /dev/null
check "done: without a commit" "$(run "done" "$work/run" 2 none 'nothing to do' | flat)" "UNAPPROVED 3 Drop b;NEXT none"
check "done: ticked" "$(grep -c '^- \[x\] 2\.' "$work/run/TASKS.md")" 1
run approve "$work/run" 3 'the user approved dropping b' > /dev/null
check "approve: in the list" "$(grep -A1 '^- \[ \] 3\.' "$work/run/TASKS.md" | tail -1)" "  - Approved: $(date +%Y-%m-%d), the user approved dropping b"
check "approve: may start, brief has it" "$(code run start "$work/run" 3) $(grep -c 'Approved: ' "$work/run/task-3.md")" "0 1"
rm -r src
run commit "$work/run" 3 'Drop b' ok -- src/b > /dev/null
check "commit: a deleted file and its folder" "$(git show --format= --name-status HEAD)" "D	src/b"
check "summary: finished" "$(run summary "$work/run" | grep -E '^(SINCE|TASKS)' | sed 's/^SINCE [0-9a-f]*/SINCE x/' | flat)" "SINCE x: 2 commits in $work/repo;TASKS DONE (4 of 4): $work/run/TASKS.md"
printf -- '- [ ] 5. Later | more\n  - Verify: x\n' >> "$work/run/TASKS.md"
check "open: a task added later" "$(run open "$work/run" | grep '^NEXT') $(rows_of)" "NEXT 5 - Later / more 1 DONE;2 DONE;3 DONE;5 PENDING"

printf '#!/bin/sh\necho "lint: bad style" >&2\nexit 1\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
run start "$work/run" 5 > /dev/null; echo z >> a
check "hook: rejects" "$(run commit "$work/run" 5 m l -- a 2>&1 >/dev/null | head -1)" "lint: bad style"
check "hook: task still open, nothing staged" "$(rows_of | tr ';' '\n' | tail -1) $(git diff --cached --name-only)" "5 IN_PROGRESS "

# Waves
wave() { new_run "## Tasks\n\n$1"; run open "$work/run" | grep '^WAVE'; }
p() { printf -- '- [ ] %s. [parallel] T\\n  - Files: %s\\n  - Verify: x\\n%b' "$1" "$2" "${3-}"; }
check "wave: separate files" "$(wave "$(p 1 '`a`')$(p 2 '`src/b` (new)')$(p 3 '`Makefile`')")" "WAVE 1 2 3"
check "wave: a shared file" "$(wave "$(p 1 '`a`, `Makefile`')$(p 2 '`b`')$(p 3 '`Makefile`')$(p 4 '`d`')")" "WAVE 1 2"
check "wave: without backticks" "$(wave "$(p 1 'a, Makefile')$(p 2 'b (new), Makefile')")" ""
check "wave: without backticks, separate" "$(wave "$(p 1 'a (new)')$(p 2 'b (new)')")" "WAVE 1 2"
check "wave: no files named" "$(wave "$(p 1 '`a`')$(p 2 '')")" ""
check "wave: a pattern" "$(wave "$(p 1 '`a`')$(p 2 '`src/*`')")" ""
check "wave: a folder" "$(wave "$(p 1 '`a`')$(p 2 '`src/`')")" ""
check "wave: ends at a dependency" "$(wave "$(p 1 '`a`')$(p 2 '`b`')$(p 3 '`c`' '  - Depends: 1\\n')$(p 4 '`d`')")" "WAVE 1 2"
check "wave: ends at an untagged task" "$(wave "$(p 1 '`a`')$(p 2 '`b`')- [ ] 3. T\n  - Files: \`c\`\n  - Verify: x\n$(p 4 '`d`')")" "WAVE 1 2"
check "wave: only from the front" "$(wave "- [ ] 1. T\n  - Files: \`c\`\n  - Verify: x\n$(p 2 '`a`')$(p 3 '`b`')")" ""

# Other places
new_run '## Tasks\n\n- [ ] 1. In the repository\n  - Verify: x\n  - Skills: known, `my:other`, gone\n'
git checkout -q mine; mv "$work/run/TASKS.md" .; git add -A; git commit -qm list; git checkout -q main
skill_in "$HOME/.claude" known
skill_in "$HOME/.claude/plugins/cache/m/my/1.0" other
git checkout -q feat; git branch -qf main
check "find: a list in the project" "$(run find)" "1 of 1 open: $work/repo/TASKS.md"
out=$(run open TASKS.md)
check "in a repository: ledger is outside" "$(git status --porcelain)$(echo "$out" | grep -c "^STARTED $HOME/.local/state/sergios-tech/tasks/repo/run-")" 1
check "in a repository: resumes" "$(run open . | grep -c '^RESUMED')" 1
out=$(run start . 1 2>&1)
check "skills: found and missing" "$(echo "$out" | grep MISSING) $(grep -c 'Before your first edit, read .*/SKILL.md' "$(echo "$out" | sed -n 's/^BRIEF //p')")" "MISSING SKILL gone 2"
echo y >> a; run commit . 1 m l -- a > /dev/null
check "in a repository: the ticked list is no stray change" "$(run changes .) $(git status --porcelain)" "  M TASKS.md"
check "find: nothing left" "$(run find)" ""
mkdir docs; printf -- '- [ ] 1. A\n  - Verify: x\n\nA note for people.\n' > docs/TASKS.md
check "find: a list elsewhere in the project" "$(run find; run open docs > /dev/null; run find)" "1 of 1 open: $work/repo/docs/TASKS.md"
check "brief: ends with the task" "$(grep -c 'A note' "$(run start docs 1 | sed -n 's/^BRIEF //p')")" 0
rm -r docs
git checkout -q main
check "open: default branch" "$(run open . | grep -c '(default branch)')" 1
git branch -qm master
check "open: default branch, older name" "$(run open . | grep -c '(default branch)')" 1

new_run '## Tasks\n\n- [ ] 1. Both\n  - Verify: x\n'
git init -q "$work/two"; echo t > "$work/two/t"; git -C "$work/two" add -A; git -C "$work/two" commit -qm two
awk -v r="$work/two" '{ print } /^Repository/ { print "Repository: " r }' "$work/run/TASKS.md" > "$work/l" && mv "$work/l" "$work/run/TASKS.md"
run open "$work/run" > /dev/null; run start "$work/run" 1 > /dev/null; echo 1 >> a; echo 1 >> "$work/two/t"
check "two repositories" "$(run commit "$work/run" 1 both ok -- "$work/repo/a" "$work/two/t" | head -1)" "COMMITTED repo@$(git rev-parse --short HEAD), two@$(git -C "$work/two" rev-parse --short HEAD)"

mkdir -p "$work/plain/run"; cd "$work/plain" || exit 1
printf '# X\n\nFolder: %s\n\n- [ ] 1. A\n  - Verify: x\n' "$work/plain" > run/TASKS.md
run open run > /dev/null
check "no repository: backup" "$(run start run 1 > /dev/null; grep -c "copy it to $work/plain/run/backup-1," run/task-1.md)" 1
check "open: no list" "$(code run open "$work/nope")" 2
printf -- '- [ ] A\n' > run/TASKS.md
check "open: tasks without numbers" "$(code run open run)" 3
check "unknown command" "$(code run push run)" 2

# ---- loop-wait.sh
export LOOP_WAIT_SECONDS=0.05 LOOP_WAIT_CALL_SECONDS=1
waits() { "$SH" "$here/loop-wait.sh" "$@"; }
loop=$tmp/loop; mkdir -p "$loop/A" "$tmp/bin"; state=$loop/A/STATE.md; cd "$tmp" || exit 1
# A stand-in for gh: each call to "pr checks" prints the next of the files 1, 2, 3 and so on, then the last again.
export GH=$tmp/gh
printf '%s\n' '#!/bin/sh' 'case "$2" in view) cat "$GH/mergeable"; exit ;; esac' 'n=$(($(cat "$GH/n") + 1)); echo $n > "$GH/n"' \
  'while [ "$n" -gt 1 ] && [ ! -f "$GH/$n" ]; do n=$((n - 1)); done; cat "$GH/$n"' > "$tmp/bin/gh"; chmod +x "$tmp/bin/gh"
polled() { # mergeable, answers... -> the result line and the number of reads
  rm -rf "$GH"; mkdir "$GH"; echo 0 > "$GH/n"; echo "$1" > "$GH/mergeable"; shift
  local n=0 answer; for answer in "$@"; do n=$((n + 1)); printf '%b' "$answer" > "$GH/$n"; done
  echo "$(PATH=$tmp/bin:$PATH waits ci A o/r 7 1 | head -1), $(cat "$GH/n") reads"
}
check "ci: green after pending" "$(polled MERGEABLE 'a\tpending\n' 'a\tpass\nb\tskipping\n')" "CI-POLL A terminal, 2 reads"
check "ci: red, even in conflict" "$(polled CONFLICTING 'a\tpass\nb\tfail\n')" "CI-POLL A terminal, 1 reads"
check "ci: cancelled is red" "$(polled UNKNOWN 'a\tcancel\n')" "CI-POLL A terminal, 1 reads"
check "ci: conflict" "$(polled CONFLICTING 'a\tpass\n')" "CI-POLL A conflict, 1 reads"
check "ci: all skipped" "$(polled MERGEABLE 'a\tskipping\nb\tskipping\n')" "CI-POLL A skipped, 1 reads"
check "ci: no checks, read twice" "$(polled MERGEABLE 'no checks reported on the branch\n')" "CI-POLL A no-checks, 2 reads"
check "ci: three errors" "$(polled MERGEABLE 'HTTP 502\n')" "CI-POLL A error, 3 reads"
check "ci: errors in between don't add up" "$(polled MERGEABLE 'HTTP 502\n' 'HTTP 502\n' 'a\tpending\n' 'HTTP 502\n' 'HTTP 502\n' 'a\tpass\n')" "CI-POLL A terminal, 6 reads"
(sleep 0.6; echo MERGEABLE > "$GH/mergeable") &
check "ci: waits while GitHub still works out whether it can merge" "$(polled UNKNOWN 'a\tpass\n' | sed 's/, 1 reads/, too early/; s/, [0-9]* reads//')" "CI-POLL A terminal"
polled MERGEABLE 'a\tpass\n' > /dev/null
check "ci: rows are printed" "$(PATH=$tmp/bin:$PATH waits ci A o/r 7 1 | tail -1)" "a	pass"
check "ci: timeout" "$(PATH=$tmp/bin:$PATH waits ci A o/r 7 0)" "CI-POLL A timeout"

stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ) old=2020-01-01T00:00:00Z
is() { printf '# A\n\nStatus: %s\nDispatch: %s\nUpdated: never\n\nUpdated: a later line\n' "$1" "$2" > "$state"; }
is SHIPPED "$stamp"; check "worker: done" "$(waits worker A w1 "$stamp" "$loop/A")" "WORKER-DONE A w1 SHIPPED"
is SHIPPED "$old"; touch -t 202001010000 "$state" "$loop/A"
check "worker: an older worker's status doesn't count" "$(waits worker A w1 2021-01-01T00:00:00Z "$loop/A")" "WORKER-STALE A w1"
is RUNNING "$old"; (sleep 1; is PARKED "$old") &
check "worker: still running, then done" "$(waits worker A w1 "$old" "$loop/A")" "WORKER-DONE A w1 PARKED"
touch -t 202001010000 "$state" "$loop/A"; is RUNNING "$old"; touch -t 202001010000 "$state" "$loop/A"; mkdir -p "$loop/wt"; echo x > "$loop/wt/new"
(sleep 1; touch -t 202001010000 "$loop/wt/new" "$loop/wt") &
check "worker: a change in its worktree is a sign of life" "$(s=$(date +%s); waits worker A w1 "$old" "$loop/A" "$loop/wt"; [ $(($(date +%s) - s)) -ge 1 ] && echo waited)" "WORKER-STALE A w1
waited"
check "worker: bad time" "$(code waits worker A w1 yesterday-ish "$loop/A")" 2

is RUNNING "$stamp"; waits beat "$state"
check "beat: one line" "$(grep -c '^Updated: 20' "$state") $(grep -c 'a later line' "$state")" "1 1"
sleep 30 & echo $! > "$tmp/pid"
is RUNNING "$stamp"
check "job: running, and says that the worker is alive" "$(waits job "$tmp/pid" "$state"; echo $?; grep -c '^Updated: 20' "$state")" "JOB running
3
1"
kill "$(cat "$tmp/pid")"; wait "$(cat "$tmp/pid")" 2>/dev/null
check "job: ended" "$(waits job "$tmp/pid" "$state")" "JOB ended"
check "job: no number" "$(code waits job "$tmp/none" "$state")" 2

check "lock: taken" "$(waits lock "$loop" verify A "$state") $(cut -d ' ' -f 1 "$loop/locks/verify/owner")" "LOCK taken A"
check "lock: again by its owner" "$(waits lock "$loop" verify A "$state")" "LOCK taken"
is RUNNING "$stamp"
check "lock: held by another" "$(waits lock "$loop" verify B "$state" | sed 's/ 20.*//'; grep -c '^Updated: 20' "$state")" "LOCK waiting: verify is held by A
1"
check "lock: waiting says so in its exit code" "$(code waits lock "$loop" verify B "$state")" 3
echo 0 > "$loop/B/.waits-for-verify"
check "lock: the limit counts over several calls" "$(code waits lock "$loop" verify B "$state" 5)" 4
check "unlock: not by another" "$(waits unlock "$loop" verify B | sed 's/ 20.*//') $([ -d "$loop/locks/verify" ] && echo held)" "LOCK not yours: A held"
(sleep 0.5; "$SH" "$here/loop-wait.sh" unlock "$loop" verify A > /dev/null) &
check "lock: free after waiting" "$(LOOP_WAIT_CALL_SECONDS=20 waits lock "$loop" verify B "$state")" "LOCK taken"
wait
waits lock "$loop" merge C "$state" > /dev/null; waits conductor "$loop" > /dev/null
check "sweep: only locks of units that don't run" "$(waits sweep "$loop" B) $(cd "$loop/locks" && echo *)" "SWEPT merge of C conductor verify"

rm -r "$loop/locks/conductor"
check "conductor: taken, then yours" "$(waits conductor "$loop"; waits conductor "$loop")" "CONDUCTOR taken
CONDUCTOR yours"
sleep 30 & other=$!
# shellcheck disable=SC1090
start=$(if [ -r "/proc/$other/stat" ]; then sed 's/.*) //' "/proc/$other/stat" | cut -d ' ' -f 20; else ps -o lstart= -p "$other" | tr -s ' ' '_'; fi)
echo "pid=$other start=$start since=x" > "$loop/locks/conductor/owner"
check "conductor: busy" "$(waits conductor "$loop"; echo $?)" "CONDUCTOR busy $other
3"
echo "pid=$other start=another since=x" > "$loop/locks/conductor/owner"
check "conductor: the number belongs to another process now" "$(waits conductor "$loop")" "CONDUCTOR taken-over"
echo "pid=$other start=$start since=x" > "$loop/locks/conductor/owner"; kill "$other"; wait "$other" 2>/dev/null
check "conductor: owner is gone" "$(waits conductor "$loop")" "CONDUCTOR taken-over"
check "loop-wait: unknown command" "$(code waits push)" 2

echo "$passed passed, $failed failed ($tmp)"
[ "$failed" -eq 0 ]
