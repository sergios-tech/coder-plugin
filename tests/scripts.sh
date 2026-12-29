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
# Started from a git hook, the tests would otherwise work on the repository that git's variables name.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars) GIT_SSH_COMMAND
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
# As large as before, and in the second in which git wrote its index: only the time of the index tells.
mkdir "$tmp/quick"; seen=''
for n in 1 2 3; do # the clock may move on between the two; then git sees the edit anyway
  (cd "$tmp/quick" && rm -rf .git && git init -q && echo 1 > f && git add f && git commit -qm one && echo 0 > f; sleep 1.1
    freeze --fingerprint > "$tmp/quick.is"; git add f; echo "$(git rev-parse HEAD) $(git write-tree)" > "$tmp/quick.want")
  seen=$seen$(cmp -s "$tmp/quick.is" "$tmp/quick.want" && echo "seen ")
done
check "an edit of the same size at once" "$seen" "seen seen seen "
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
copy=$(reader d copy main)
check "copy from a subfolder holds every file too" "$(cd "$copy" && find . -type f | sort | tr '\n' ' ')" "./.gitattributes ./a ./d/n b "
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
# Nothing outside the repository is read
echo private > "$tmp/private"; mkdir "$tmp/plain"; echo private > "$tmp/plain/x"; ln -s "$tmp/plain" "$tmp/read/out"
refuse diff --no-index /dev/null "$tmp/private"
refuse diff --no-index /dev/null a
refuse diff /dev/null "$tmp/private"
refuse diff --stat -- ../private a
refuse diff a d/../../private
refuse diff /dev/null out/x
refuse diff ../plain out/
refuse grep --no-index -e private
check "refused: a folder that is no repository" "$(code reader "$tmp/plain" grep --no-index -e '') $(code reader "$tmp/plain" diff /dev/null x) $(code reader "$tmp/plain" status)" "2 2 2"
check "refused: outside, from a subfolder" "$(code reader d diff ../a ../../private)" 2
check "two paths inside are compared" "$(reader . diff -- a "$tmp/read/d/n b"; code reader . diff -- a 'd/n b') $(reader d diff --name-only HEAD~1 -- ../a) $(code reader . diff HEAD out)" "0 a 0"
echo x >> a; check "a value that looks like a path" "$(reader . diff HEAD -S /tmp --stat; code reader . diff HEAD -S /tmp)" 0
check "two trees" "$(reader . diff --name-only 'main~1^{tree}' 'main^{tree}') $(reader . diff --no-indent-heuristic --name-only HEAD -- a)" "a a"
git checkout -q a; rm out; git worktree add -q "$tmp/read tree" main~1 2>/dev/null
check "in a worktree" "$(reader "$tmp/read tree" show HEAD:a) $(reader "$tmp/read tree/d" diff --name-only main -- ../a) $(ls "$(reader "$tmp/read tree/d" copy main)" | tr '\n' ' ')" "FOO a a d "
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
check "list: CRLF, with every field" "$(list "$(printf '%s' "$one$two$table" | sed 's/\\n/\\r\\n/g')")" "0 "
check "list: CRLF, empty proof" "$(list '- [ ] 1. A\r\n  - Verify:\r\n')" "1 task 1: has neither Verify nor Done when;"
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
check "list: everything is blocked" "$(list '## Blocked on you\n\n- Which one?\n\n## Coverage\n| Demand | What | Tasks |\n|---|---|---|\n| AC-1 | a | blocked |\n')" "0 "
check "list: no task, and nothing blocked" "$(list '## Blocked on you\n\n- None\n')" '1 no tasks: none of the lines starts with "- [ ] <number>. <title>";'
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

# ---- check-ticket.sh
judged() { # options and file -> exit code, then what it says without the summary
  "$SH" "$here/check-ticket.sh" "$@" > "$tmp/result"
  echo "$? $(sed '$d' "$tmp/result" | tr '\n' ';')"
}
ticket() { # type, text -> the same
  printf '%b' "$2" > "$tmp/ticket.md"; judged --type "$1" "$tmp/ticket.md"
}
swap() { # name of an example, sed commands... -> the same for the changed example
  local name=$1 args=(); shift
  for edit in "$@"; do args+=(-e "$edit"); done
  sed "${args[@]}" "$tmp/$name.md" > "$tmp/ticket.md"; judged --type "$name" "$tmp/ticket.md"
}
for name in story task bug; do
  guide=$here/../skills/coder-tickets/references/$name.md
  awk '/^````markdown/ { on = 1; next } /^````$/ { on = 0 } on' "$guide" > "$tmp/$name.md"
  awk '/^```markdown/ { on = 1; next } /^```$/ { on = 0 } on' "$guide" > "$tmp/template.md"
  check "ticket: the example of a $name" "$(judged --type "$name" "$tmp/$name.md")" "0 "
  check "ticket: a $name is recognized" "$("$SH" "$here/check-ticket.sh" "$tmp/$name.md" | tail -1)" "$(tail -1 "$tmp/result")"
  check "ticket: the bare template of a $name" "$(judged --type "$name" "$tmp/template.md" | cut -c 1-17)$(grep -vc 'left over from the template$' "$tmp/result")" "1 PROBLEM line 1:1"
done
check "ticket: summary" "$(tail -1 "$tmp/result" | cut -d , -f 1-3)" "bug: 12 of 12 blocks, 3 criteria, 0 open"
check "ticket: open points are counted" "$("$SH" "$here/check-ticket.sh" "$tmp/story.md")" "story: 3 of 3 blocks, 5 criteria, 1 open, 0 to verify, 0 problems, 0 warnings"
check "ticket: CRLF" "$(sed "s/\$/$(printf '\r')/" "$tmp/bug.md" > "$tmp/ticket.md"; judged "$tmp/ticket.md")" "0 "
check "ticket: a name like an assignment" "$(cp "$tmp/task.md" "$tmp/type=bug"; cd "$tmp" && judged "type=bug")" "0 "

# The title
short='\n\n## Info\n\nAs a baker,\nI want x,\nso that y.\n\n## Technical Notes\n\nNone.\n\n## Acceptance Criteria\n\n- The oven rings after 5 minutes.\n'
check "title: good" "$(ticket story "# Bake a cake$short")" "0 "
check "title: missing" "$(ticket story "${short#??}")" '1 PROBLEM no title: the first line reads "# <title>";'
check "title: an empty file" "$(ticket story '\n' | cut -d ';' -f 1)" '1 PROBLEM no title: the first line reads "# <title>"'
check "title: no heading" "$(ticket story "Bake a cake$short")" '1 PROBLEM line 1: the title is no heading; write "# <title>";'
eighty=$(printf 'ab cd fgh %.0s' 1 2 3 4 5 6 7 8)
check "title: 80 characters" "$(ticket story "# ${eighty% }x$short")" "0 "
check "title: 81 characters" "$(ticket story "# ${eighty}x$short")" "1 PROBLEM the title has 81 characters (at most 80);"
check "title: characters, not bytes" "$(ticket story "# $(printf '%s' "${eighty% }" | sed 's/ab/\\303\\251\\342\\202\\254/g')x$short")" "0 "
check "title: full stop" "$(ticket story "# Bake a cake.$short")" "1 PROBLEM the title ends with a full stop;"
for title in 'Story: bake a cake' '[Story] Bake a cake' 'User story - bake a cake' 'Bug : cake is burnt' 'TASK \0342\0200\0224 bake a cake' 'Bake a cake (task)'; do
  check "title: $title" "$(ticket story "# $title$short")" "1 PROBLEM the title names the type, which has a place of its own in a tracker;"
done
check "title: a task list is no type" "$(ticket story "# Task list shows the oldest first$short")" "0 "
check "title: too short" "$(ticket story "# Cake$short")" "0 WARN the title has fewer than three words;"
check "title: no symptom" "$(swap bug '1s/.*/# Login bug: it does not work/')" '0 WARN the title says "bug"; name the symptom;WARN the title says "does not work"; name what happens instead;'

# The blocks
check "blocks: missing" "$(swap task '/^## Scope/,/^$/d')" '1 PROBLEM the block "Scope" is missing;'
check "blocks: wrong order" "$(swap task 's/^## Scope/## X/; s/^## Tests/## Scope/; s/^## X/## Tests/')" '1 PROBLEM line 34: "Out of Scope" comes after "Tests"; the order is Info, Technical Details, Acceptance Criteria, Scope, Out of Scope, Authorization, Tests, Summary;'
check "blocks: twice" "$(ticket story "# Bake a cake$short\n## Info\n\nmore\n")" '1 PROBLEM line 17: the block "Info" is there twice;'
check "blocks: of another type" "$(ticket story "# Bake a cake$short\n## Scope\n\n- all of it\n")" '1 PROBLEM line 17: a story has no block "scope";'
check "blocks: unknown" "$(ticket story "# Bake a cake$short\n## Links\n\n- a page\n")" '0 WARN line 17: "links" is no block of the template;'
check "blocks: a heading inside one" "$(swap story 's/^- Orders.*/### Tests/')" "0 "
none_in() { printf '%s' "# Bake a cake$short" | sed "s/None\\./$1/"; }
check "blocks: not applicable" "$(ticket story "$(none_in 'Not applicable')")" "0 "
empty='1 PROBLEM line 9: "Technical Notes" is empty; write "None." or "Not applicable.";'
check "blocks: empty" "$(ticket story "$(none_in '')")" "$empty"
check "blocks: only a label" "$(ticket story "$(none_in '**Unit:**')")" "1 PROBLEM line 11: nothing follows \"Unit:\";${empty#1 }"
check "blocks: only a comment" "$(ticket story "$(none_in '<!-- what\\n\\nto do -->')")" "1 WARN line 11: a comment, perhaps left over from the template;${empty#1 }"
check "blocks: only output" "$(ticket story "$(none_in '```\\n<some output here>\\n```')")" "0 "
check "blocks: open code" "$(ticket story "# Bake a cake$short\n\`\`\`\nx\n")" "1 PROBLEM line 17: the code block is never closed;"
check "blocks: label before a label" "$(ticket story "$(none_in '- **Cause:**\\n- **Place:** x\\n- Two:\\n  - a')")" '1 PROBLEM line 11: nothing follows "Cause:";'
check "blocks: empty item" "$(ticket story "$(none_in '- a\\n-\\n- [ ]')")" "1 PROBLEM line 12: an empty list item;PROBLEM line 13: an empty list item;"
check "blocks: the same twice" "$(ticket story "$(none_in '- The oven rings after 5 minutes')")" "0 WARN line 15: says the same as line 11;"

# What a type needs
check "story: no role" "$(ticket story "# Bake a cake$(printf '%s' "$short" | sed 's/As a baker/The baker/')")" '1 PROBLEM line 3: the info of a story reads "As a ...", "I want ...", "So that ...";'
check "story: in one line" "$(ticket story "# Bake a cake$(printf '%s' "$short" | sed 's/,\\nI/, I/; s/,\\nso/, so/')")" "0 "
check "bug: steps without numbers" "$(swap bug 's/^[12]\. /- /')" "1 PROBLEM line 14: the steps to reproduce are not numbered;"
check "bug: no steps" "$(swap bug 's/^1\. .*/None./; /^2\. /d')" "0 WARN line 14: without steps nobody can reproduce the bug;"
check "bug: no effort and severity" "$(swap bug '/^- Effort/d; /^- Severity/d')" '0 WARN no line "Effort: ...";WARN no line "Severity: ...";'

# The criteria
criteria() { ticket story "# Bake a cake${short%- The oven*}$1"; }
check "criteria: none" "$(criteria 'None.\n')" "1 PROBLEM no acceptance criterion: each one is a list item;"
check "criteria: no list" "$(criteria 'The oven rings.\n')" "1 PROBLEM no acceptance criterion: each one is a list item;"
check "criteria: boxes, numbers and parts" "$(criteria '- [ ] a\n- [x] b:\n  - c\n1. d\n   and more\n')$(tail -1 "$tmp/result")" "0 story: 3 of 3 blocks, 3 criteria, 0 open, 0 to verify, 0 problems, 0 warnings"
check "criteria: vague" "$(criteria '- The oven works\n  correctly.\n- It is user-friendly, etc.\n')" '1 PROBLEM line 15: no test can prove "works correctly" wrong;PROBLEM line 17: no test can prove "user-friendly" wrong;'
check "criteria: perhaps vague" "$(criteria '- It closes the door properly.\n')" '0 WARN line 15: can a test prove "properly" wrong?;'
check "criteria: vague words in code and quotes" "$(criteria '- It prints "works fine" for `is fast`.\n- Networks finely reset.\n')" "0 "

# What is left over
check "left over: to be filled in" "$(ticket story "$(none_in '- TODO\\n- **Place:** ...\\n- It costs TBD.')")" '1 PROBLEM line 11: "TODO" is still to be filled in;PROBLEM line 12: "Place: ..." is still to be filled in;WARN line 13: something is still to be filled in;'
check "left over: a TODO in the code is a fact" "$(ticket story "$(none_in 'The TODO in `a.py` asks for `<some more words>`.')")" "0 "
check "left over: one word" "$(ticket story "$(none_in 'See <place>.')")" '0 WARN line 11: "<place>" may be left over from the template, unless it is code; that needs backticks;'
check "left over: links, HTML and code" "$(ticket story "$(none_in '<https:\/\/example.com\/a> <kbd>x<\/kbd> <br \/> <img src=\"a b\"> List<int or str> 1 < 2 > 0')")" "0 "

# Without markup, and with blocks of the project
text='Bake a cake\n\nInfo:\n\nAs a baker,\nI want x,\nso that y.\n\nTechnical Notes\n\nIt prints this:\n\n    <no such oven>\n\nAcceptance Criteria\n\n- The oven rings.\n'
check "text: good" "$(ticket story "$text")" "0 "
check "text: missing block" "$(ticket story "$(printf '%s' "$text" | sed 's/Technical Notes/Notes/')")" '1 PROBLEM the block "Technical Notes" is missing;'
own='# Cake is burnt\n\n**What happened?**\n\nIt is black.\n\n**Version:**\n\n1.2\n'
own_check() { printf '%b' "$1" > "$tmp/ticket.md"; judged --blocks "$2" "$tmp/ticket.md"; }
no_criteria='WARN the template has no block "Acceptance criteria"; say elsewhere when the work is done;'
check "own blocks: bold" "$(own_check "$own" 'What happened?|Version')" "0 $no_criteria"
check "own blocks: order" "$(own_check "$own" 'Version | What happened?')" "1 PROBLEM line 7: \"Version\" comes after \"What happened?\"; the order is Version, What happened?;$no_criteria"
check "own blocks: headings, with a criterion" "$(own_check '# Cake is burnt\n\n### Version\n\n1\n\n### Acceptance criteria\n\n- x works fine\n\n### Tests\n\n- y\n' 'Version|Acceptance criteria')" '1 WARN line 11: "tests" is no block of the template;PROBLEM line 9: no test can prove "works fine" wrong;'
check "own blocks: empty" "$(own_check '# Cake is burnt\n\n### Version\n\n### Acceptance criteria\n' 'Version|Acceptance criteria')" '1 PROBLEM line 3: "Version" is empty; write "None." or "Not applicable.";PROBLEM line 5: "Acceptance criteria" is empty; write "None." or "Not applicable.";PROBLEM no acceptance criterion: each one is a list item;'
form() { code "$SH" "$here/check-ticket.sh" "$@"; }
check "ticket: wrong calls" "$(form) $(form "$tmp") $(form "$tmp/nope.md") $(form --type epic "$tmp/bug.md") $(form --type) $(form --blocks '' "$tmp/bug.md") $(form "$tmp/bug.md" "$tmp/bug.md") $(form --what "$tmp/bug.md")" "2 2 2 2 2 2 2 2"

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
mv "$today-new-idea/PLAN.md" "$today-new-idea/ARCHITECTURE.md"
check "folder: a name never leads to a report" "$(folder new-idea)" "$today-new-idea-2"
mv "$today-new-idea/ARCHITECTURE.md" "$today-new-idea/TICKET.md"
check "folder: a name never leads to a ticket" "$(folder new-idea)" "$today-new-idea-2"
mv "$today-new-idea/TICKET.md" "$today-new-idea/42.md"
check "folder: a name never leads to a folder that holds something" "$(folder new-idea)" "$today-new-idea-2"
mkdir -p "$tmp/Other Shop/sub" && git init -q "$tmp/Other Shop"
check "folder: named after the checkout" "$(folder idea "$tmp/Other Shop/sub")" "${today%/my-shop/*}/other-shop/${today##*/}-idea"
check "folder: named after a folder that is no checkout" "$(cd "$tmp" && folder idea "my run")" "${today%/my-shop/*}/my-run/${today##*/}-idea"
check "folder: no such checkout" "$(code folder idea "$tmp/nope") $(code folder idea . .)" "2 2"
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
# A list by hand may have its tags at the end of the line. A step that needs approval must not start because of that.
new_run '## Tasks\n\n- [ ] 1. Change a [hard]\n  - Verify: `true`\n- [ ] 2. Drop b [hard] [approval]\n  - Verify: `true`\n- [ ] 3. Read a[small] and [this]\n  - Verify: `true`\n'
out=$(run open "$work/run")
check "open: tags at the end" "$(echo "$out" | grep -E '^(NEXT|UNAPPROVED)' | flat)" "NEXT 1 [hard] Change a;UNAPPROVED 2 Drop b"
check "start: tag at the end, without approval" "$(code run start "$work/run" 2)" 3
run approve "$work/run" 2 "dropping b" > /dev/null
check "start: tag at the end, approved" "$(code run start "$work/run" 2)" 0
check "start: brackets that are no tags stay" "$(run start "$work/run" 3 | grep '^TASK')" "TASK 3 - Read a[small] and [this]"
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

new_run '## Tasks\n\n- [ ] 1. A\n  - Verify: x\n'
run open "$work/run" > /dev/null; run start "$work/run" 1 > /dev/null; run fail "$work/run" 1 'tests failed' > /dev/null
run start "$work/run" 1 > /dev/null; echo x >> a
check "commit: after a failure the record holds only the commit" "$(run commit "$work/run" 1 m l -- a | head -1)" "COMMITTED $(git rev-parse --short HEAD)"

new_run '## Tasks\n\n- [ ] 1. A\n  - Verify: x\n'
echo theirs >> src/b; run open "$work/run" > /dev/null; git commit -qm 'the user commits one' -- mine
check "resume: a file committed since then is free" "$(run open "$work/run" | grep '^REPOSITORY') $(grep '^Changed before' "$work/run/.tasks-state.md")" "REPOSITORY $work/repo on feat, 1 files were changed before the run Changed before the run: $work/repo/src/b"
run start "$work/run" 1 > /dev/null; echo x >> mine
check "resume: its new edits can be committed" "$(code run commit "$work/run" 1 m l -- mine) $(code run commit "$work/run" 1 m l -- src/b)" "0 3"
mv .git .away; run open "$work/run" > /dev/null 2>&1; mv .away .git
check "resume: notes stay when git can't read the repository" "$(grep -c '^Changed before' "$work/run/.tasks-state.md")" 1

new_run '## Blocked on you\n\n- Which one?\n'
check "open: a list without tasks" "$(run open "$work/run" 2>&1) $(code run open "$work/run") $([ -e "$work/run/.tasks-state.md" ] || echo none)" "task-run: no tasks in the list yet 3 none"

new_run '## Tasks\n\n- [ ] 1. A\n  - Verify: x\n  - Covers: AC-1\n  - Skills: coder-verify, plain\n\n## Coverage\n\n| Demand | What | Tasks |\n|---|---|---|\n| AC-1 | a is changed | 1 |\n'
awk '{ printf "%s\r\n", $0 }' "$work/run/TASKS.md" > "$work/l" && mv "$work/l" "$work/run/TASKS.md"
tool_home=$HOME/.claude; skill_in "$tool_home" plain; tool_home=$tool_home/skills; echo 'run "${CLAUDE_SKILL_DIR}/x.sh"' >> "$tool_home/plain/SKILL.md"
run open "$work/run" > /dev/null
check "start: CRLF, every skill is found" "$(run start "$work/run" 1 2>&1 | grep MISSING)" ""
check "brief: CRLF, the last demand" "$(grep -c '^- AC-1: a is changed' "$work/run/task-1.md")" 1
check "brief: what the folders in a skill's file stand for" "$(grep '^In it, ' "$work/run/task-1.md" | flat)" "In it, \${CLAUDE_PLUGIN_ROOT} stands for ${here%/scripts};In it, \${CLAUDE_SKILL_DIR} stands for $tool_home/plain"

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

# ---- change-history.sh
history() { "$SH" "$here/change-history.sh" "$@"; }
listed() { # the first words of a list's title -> its rows, from the output in $tmp/result
  awk -v t="$1" 'index($0, t) == 1 { on = 1; next } $0 == "" { on = 0 } on' "$tmp/result" |
    sed 's/ [0-9a-f]\{7,\}//g; s/  *$//; s/   */ /g; s/^ *//' | flat
}
"$SH" "$here/../tests/fixtures/make-shape-repo.sh" "$tmp/shape" > /dev/null; cd "$tmp/shape" || exit 1
history > "$tmp/result"
check "history: the idea in five places" "$(listed 'CHANGE TOGETHER in different')" "5 of 5 and 5 shop/api/window.py + shop/cart/totals.py;5 of 5 and 5 shop/api/window.py + shop/invoices/text.py;5 of 5 and 5 shop/cart/totals.py + shop/invoices/text.py;4 of 5 and 5 shop/api/window.py + shop/mail/receipt.py;4 of 5 and 5 shop/cart/totals.py + shop/mail/receipt.py;4 of 5 and 5 shop/invoices/text.py + shop/mail/receipt.py"
check "history: pairs name their commits" "$(git log -1 --format=%s "$(sed -n 's/.*receipt.py  *\([0-9a-f][0-9a-f]*\) .*/\1/p' "$tmp/result" | head -1)")" "Round Swiss francs to the next 0.05"
check "history: changes, repairs, size, last change" "$(listed 'CHANGE MOST' | tr ';' '\n' | grep -E 'rates|orders|receipt' | flat)" "5 0 41 2025-12-22 shop/tax/rates.py;5 1 10 2025-12-08 shop/mail/receipt.py;3 1 13 2025-12-08 shop/export/orders.py"
check "history: repairs" "$(listed 'REPAIRED MOST')" "1 of 3 shop/export/orders.py;1 of 5 shop/mail/receipt.py"
check "history: what doesn't count" "$(sed -n '2,5p' "$tmp/result" | flat)" "commits counted=25 from 2025-01-06 to 2026-01-05;not counted=1 that only move or format code, 0 too large to tell;repairs=2;history=enough"
check "history: nothing is left behind" "$(git status --porcelain)$(find "$tmp" -maxdepth 1 -name 'history.*')" ""
history --since HEAD~4 > "$tmp/short"
for setting in 'color.ui always' 'diff.noprefix true' 'diff.external false' 'log.showSignature true' 'grep.patternType fixed' 'grep.column true' 'diff.renames false' 'log.date relative'; do
  # shellcheck disable=SC2086
  git config $setting
done
check "history: the user's settings of git don't matter" "$({ history; history --since HEAD~4; } | cmp - <(cat "$tmp/result" "$tmp/short") && echo same)" same
history -- ./shop/mail/ > "$tmp/result"
check "history: a path and its partners" "$(listed 'CHANGE MOST') $(listed 'CHANGE TOGETHER in different' | tr ';' '\n' | grep -c receipt)" "5 1 10 2025-12-08 shop/mail/receipt.py 3"
history --since HEAD~4 -- shop > "$tmp/result"
check "history: too short, so size and users" "$(grep -E '^(commits|history)' "$tmp/result" | flat) $(listed 'SIZE AND USERS' | cut -d ';' -f 1-3)" "commits counted=4 from 2025-11-24 to 2026-01-05;history=short 23 3 shop/invoices/text.py;41 1 shop/tax/rates.py;17 2 shop/stock/supplier.py"
check "history: since a day" "$(history --since 2025-12-01 | grep '^commits')" "commits counted=3 from 2025-12-08 to 2026-01-05"
check "history: wrong calls" "$(code history --since soonish) $(code history --since) $(code history -- nope) $(code history shop) $(code history --dir "$tmp")" "2 2 2 2 2"

mkdir "$tmp/hist" && cd "$tmp/hist" && git init -q && mkdir a b c gen 'my d'
check "history: no commits yet" "$(history | grep -E '^(commits|history)' | flat)" "commits counted=0;history=short"
pair() { echo "$1" >> a/x; echo "$1" >> b/y; git add -A; git commit -qm "$1"; } # changes both
printf 'def far(one, two):\n    return one - two\n\n\ndef near(one):\n    return far(one, 1)\n' > c/one.py
echo 'import os' > c/two.py; echo 'from c.one import far' > c/three.py; echo 1 > c/old; echo x > gen/api; echo 'gen/* linguist-generated' > .gitattributes
printf '# Code generated by a tool\n0\n' > c/made.py; echo 1 > go.sum; echo 1 > 'my d/a b'; echo 1 > c/test_two.py
echo 0 > a/x; echo 0 > b/y; echo first > c/name; git add -A; git commit -qm one
for i in 1 2 3; do
  echo "$i" | tee -a gen/api go.sum c/made.py c/old c/test_two.py >> c/two.py; echo "$i" >> 'my d/a b'; pair "Change $i"
done
history > "$tmp/result"
check "history: lock and generated files don't count" "$(listed 'CHANGE MOST')" "3 0 4 $(date +%Y-%m-%d) a/x;3 0 4 $(date +%Y-%m-%d) b/y;3 0 4 $(date +%Y-%m-%d) c/old;3 0 4 $(date +%Y-%m-%d) c/test_two.py;3 0 4 $(date +%Y-%m-%d) c/two.py;3 0 4 $(date +%Y-%m-%d) my d/a b"
check "history: no test in a pair, those of one folder apart" "$(grep -c '+.*test_two' "$tmp/result") $(listed 'CHANGE TOGETHER in one')" "0 3 of 3 and 3 c/old + c/two.py"
idle() { git add -A; git commit -qm "$1"; history | sed -n 's/^not counted=\([0-9]*\) .* \([0-9]*\) too.*/\1 \2/p'; }
counted() { history | awk -v f="$1" '/^REPAIRED/ { past = 1 } !past && $NF == f { print $1 }'; } # how often a file changed
printf 'def far(\n        one,\n        two,\n):\n    return one - two\n\n\ndef near(one):\n    return far(one, 1)\n' > c/one.py
sed 's/$/  /' 'my d/a b' > "$tmp/w"; cat "$tmp/w" > 'my d/a b'
check "history: wrapped anew and other spaces" "$(idle format)" "1 0"
printf 'from c.one import far\n\n\ndef near(one):\n    return far(one, 1)\n' > c/near.py
printf 'def far(\n        one,\n        two,\n):\n    return one - two\n' > c/one.py
check "history: a function moved to a new file" "$(git add -A; git commit -qm move; counted c/one.py)" ""
git mv c/one.py c/far.py; echo 'from c.far import far' > c/three.py
check "history: moved with its imports" "$(idle 'move again')" "2 0"
printf 'def far(\n        one,\n        two,\n):\n    return two - one\n' > c/far.py; git commit -qam 'Fix the order'
echo '-- a/no' >> c/far.py; git commit -qam 'Look like a header'; echo '++ b/no' > c/far.py; git commit -qam 'And away'
history > "$tmp/result"
check "history: swapped words count, headers in the text don't matter" "$(listed 'CHANGE MOST' | tr ';' '\n' | grep c/far)" "3 1 1 $(date +%Y-%m-%d) c/far.py"
git mv c/old c/older; git commit -qm m; echo 5 >> c/older; git commit -qam n; git mv c/older c/oldest; echo other > c/old; git add -A; git commit -qm o; echo 6 >> c/oldest; git commit -qam p
check "history: two new names, and a new file with the first" "$(counted c/oldest) $(counted c/old)" "5 "
for i in 1 2; do echo "$i" >> c/name; git commit -qam "old $i"; done; git rm -q c/name; git commit -qm gone; echo another > c/name
for i in 1 2 3; do git add -A; git commit -qm "new $i"; echo "$i" >> c/name; done; git commit -qam 'new 4'; git mv c/name c/title; git commit -qm m
check "history: an earlier file of the same name is another one" "$(counted c/title)" 3
mkdir many; for i in 1 2 3 4 5 6 7 8 9; do for j in 1 2 3 4 5 6; do echo 1 > "many/$i$j"; done; done; git add -A; git commit -qm many
for f in many/*; do echo 2 >> "$f"; done
check "history: a commit of 54 files" "$(idle many)" "4 2"
git mv many lots; for i in 1 2; do echo $i >> lots/11; git add -A; git commit -qm lots; done
check "history: names after a large move" "$(echo 3 >> lots/11; git commit -qam more; counted lots/11)" 2
check "history: --dir" "$(cd / && history --dir "$tmp/hist/c" | sed -n 1p)" "root=$(cd "$tmp/hist" && pwd -P)"
git clone -q --depth 2 "file://$tmp/hist" "$tmp/shallow"
check "history: a shallow clone" "$(history --dir "$tmp/shallow" | sed -n 2p)" "This clone is shallow: older commits exist but are not here."

# ---- loop-wait.sh
export LOOP_WAIT_SECONDS=0.05 LOOP_WAIT_CALL_SECONDS=1
waits() { "$SH" "$here/loop-wait.sh" "$@"; }
loop=$tmp/loop; mkdir -p "$loop/A" "$tmp/bin"; state=$loop/A/STATE.md; cd "$tmp" || exit 1
# A stand-in for gh: each call to "pr checks" prints the next of the files 1, 2, 3 and so on, then the last again.
# "pr view" reads pr.json, with only the fields that were asked for, and runs the filter that it was given. Without
# jq it prints the answer that the filter should give.
export GH=$tmp/gh
command -v jq > /dev/null || echo "loop-wait.sh: the filters for gh were not tested, because that needs jq"
cat > "$tmp/bin/gh" <<'END'
#!/bin/sh
if [ "$2" = view ]; then
  echo >> "$GH/views"
  [ -f "$GH/pr.json" ] || exit 1
  while [ $# -gt 0 ]; do case $1 in --json) fields=$2 ;; -q) filter=$2 ;; esac; shift; done
  if command -v jq > /dev/null; then jq "{$fields}" "$GH/pr.json" | jq -r "$filter"
  else case $fields in *Rollup*) cat "$GH/checks.txt" ;; *) cat "$GH/state.txt" ;; esac; fi
  exit
fi
n=$(($(cat "$GH/n") + 1)); echo $n > "$GH/n"
while [ "$n" -gt 1 ] && [ ! -f "$GH/$n" ]; do n=$((n - 1)); done
cat "$GH/$n"
END
chmod +x "$tmp/bin/gh"
github() { # STATE MERGEABLE [MERGE-COMMIT|- [canceled|failed CONCLUSION|none...]] -> what "pr view" answers from now on
  local state=$1 mergeable=$2 merge=${3--} checks=${4-failed} all='' one commit=null
  [ $# -lt 4 ] || shift 4
  [ "$merge" = - ] || commit="{\"oid\": \"$merge\"}"
  for one in "$@"; do [ "$one" != none ] || one=''; all="$all${all:+, }{\"conclusion\": \"$one\"}"; done
  echo "$checks" > "$GH/checks.txt"; [ "$merge" != - ] || merge=head123
  echo "$state $merge $mergeable" > "$GH/state.txt"
  printf '{"state": "%s", "mergeable": "%s", "mergeCommit": %s, "headRefOid": "head123", "statusCheckRollup": [%s]}\n' \
    "$state" "$mergeable" "$commit" "$all" > "$GH/pr.new"; mv -f "$GH/pr.new" "$GH/pr.json"
}
polled() { # what github gets, or nothing when gh can't read it; answers... -> the result line and the number of reads
  rm -rf "$GH"; mkdir "$GH"; echo 0 > "$GH/n"
  # shellcheck disable=SC2086
  [ -z "$1" ] || github $1; shift
  local n=0 answer; for answer in "$@"; do n=$((n + 1)); printf '%b' "$answer" > "$GH/$n"; done
  echo "$(PATH=$tmp/bin:$PATH waits ci A o/r 7 1 | head -1), $(cat "$GH/n") reads"
}
check "ci: green after pending" "$(polled 'OPEN MERGEABLE' 'a\tpending\n' 'a\tpass\nb\tskipping\n')" "CI-POLL A terminal, 2 reads"
check "ci: red, even in conflict" "$(polled 'OPEN CONFLICTING - failed SUCCESS FAILURE' 'a\tpass\nb\tfail\n')" "CI-POLL A terminal, 1 reads"
check "ci: only canceled, though gh prints fail" "$(polled 'OPEN UNKNOWN - canceled CANCELLED SUCCESS SKIPPED NEUTRAL' 'a\tfail\nb\tpass\n')" "CI-POLL A canceled, 1 reads"
check "ci: canceled and failed is red" "$(polled 'OPEN UNKNOWN - failed CANCELLED FAILURE' 'a\tfail\nb\tfail\n')" "CI-POLL A terminal, 1 reads"
check "ci: a cancellation that can't be confirmed is red" "$(polled 'OPEN UNKNOWN' 'a\tcancel\n')" "CI-POLL A terminal, 1 reads"
check "ci: conflict" "$(polled 'OPEN CONFLICTING' 'a\tpass\n')" "CI-POLL A conflict, 1 reads"
check "ci: all skipped" "$(polled 'OPEN MERGEABLE' 'a\tskipping\nb\tskipping\n')" "CI-POLL A skipped, 1 reads"
check "ci: no checks, read twice" "$(polled 'OPEN MERGEABLE' 'no checks reported on the branch\n')" "CI-POLL A no-checks, 2 reads"
check "ci: three errors" "$(polled 'OPEN MERGEABLE' 'HTTP 502\n')" "CI-POLL A error, 3 reads"
check "ci: errors in between don't add up" "$(polled 'OPEN MERGEABLE' 'HTTP 502\n' 'HTTP 502\n' 'a\tpending\n' 'HTTP 502\n' 'HTTP 502\n' 'a\tpass\n')" "CI-POLL A terminal, 6 reads"
(sleep 0.6; github OPEN MERGEABLE) &
check "ci: waits while GitHub still works out whether it can merge" "$(polled 'OPEN UNKNOWN' 'a\tpass\n' | sed 's/, 1 reads/, too early/; s/, [0-9]* reads//')" "CI-POLL A terminal"
polled 'OPEN MERGEABLE' 'a\tpass\n' > /dev/null
check "ci: rows are printed" "$(PATH=$tmp/bin:$PATH waits ci A o/r 7 1 | tail -1)" "a	pass"
check "ci: canceled, and one has no result yet" "$(polled 'OPEN UNKNOWN - failed CANCELLED none' 'a\tfail\n')" "CI-POLL A terminal, 1 reads"
check "ci: merged, though a check is red" "$(polled 'MERGED UNKNOWN abc123 failed FAILURE' 'a\tfail\n')" "CI-POLL A merged abc123, 1 reads"
check "ci: merged, without a merge commit" "$(polled 'MERGED UNKNOWN' 'a\tpass\n')" "CI-POLL A merged head123, 1 reads"
check "ci: closed, with canceled checks" "$(polled 'CLOSED UNKNOWN - canceled CANCELLED' 'a\tfail\n')" "CI-POLL A closed, 1 reads"
check "ci: closed, without checks" "$(polled 'CLOSED UNKNOWN' 'no checks reported on the branch\n')" "CI-POLL A closed, 2 reads"
check "ci: green, but the pull request can't be read" "$(polled '' 'a\tpass\n')" "CI-POLL A error, 3 reads"
github OPEN MERGEABLE
check "ci: timeout" "$(PATH=$tmp/bin:$PATH waits ci A o/r 7 0)" "CI-POLL A timeout"

stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ) old=2020-01-01T00:00:00Z
is() { printf '# A\n\nStatus: %s\nDispatch: %s\nUpdated: never\n\nUpdated: a later line\n' "$1" "$2" > "$state"; }
is SHIPPED "$stamp"; check "worker: done" "$(waits worker A w1 "$stamp" "$loop/A")" "WORKER-DONE A w1 SHIPPED"
is SHIPPED "$old"; touch -t 202001010000 "$state" "$loop/A"
check "worker: an older worker's status doesn't count" "$(waits worker A w1 2021-01-01T00:00:00Z "$loop/A")" "WORKER-STALE A w1"
# The files are old, but the worker began just now and has not written anything yet.
is SHIPPED "$old"; touch -t 202001010000 "$state" "$loop/A"
(sleep 1; is SHIPPED "$stamp") &
check "worker: a new one gets time to begin" "$(waits worker A w1 "$stamp" "$loop/A")" "WORKER-DONE A w1 SHIPPED"
wait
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
check "lock: waiting tells the caller to start nothing" "$(waits lock "$loop" verify B "$state" | grep -c "Start nothing that needs it")" 1
check "lock: work joined with && does not start" "$(waits lock "$loop" verify B "$state" > /dev/null && echo started)" ""
echo 0 > "$loop/B/.waits-for-verify"
check "lock: the limit counts over several calls" "$(code waits lock "$loop" verify B "$state" 5)" 4
check "unlock: not by another" "$(waits unlock "$loop" verify B | sed 's/ 20.*//') $([ -d "$loop/locks/verify" ] && echo held)" "LOCK not yours: A held"
(sleep 0.5; "$SH" "$here/loop-wait.sh" unlock "$loop" verify A > /dev/null) &
check "lock: free after waiting" "$(LOOP_WAIT_CALL_SECONDS=20 waits lock "$loop" verify B "$state")" "LOCK taken"
wait
waits lock "$loop" merge C "$state" > /dev/null; waits conductor "$loop" > /dev/null
check "sweep: only locks of units that don't run" "$(waits sweep "$loop" B) $(cd "$loop/locks" && echo *)" "SWEPT merge of C conductor verify"

waits unlock "$loop" verify B > /dev/null
name='merge-app-release/1.2'
check "lock: a name with a slash" "$(waits lock "$loop" $name A "$state"; code waits lock "$loop" $name B "$state"; waits unlock "$loop" $name A)" "LOCK taken
3
LOCK released"
waits lock "$loop" $name A "$state" > /dev/null
check "sweep: a name with a slash" "$(waits sweep "$loop" B)" "SWEPT merge-app-release-1.2 of A"
echo 0 > "$loop/A/.waits-for-verify"; echo 0 > "$loop/B/.waits-for-verify"; waits lock "$loop" verify C "$state" > /dev/null
check "sweep: the waits of units that don't run" "$(waits sweep "$loop" B C)$(ls "$loop/A/.waits-for-verify" "$loop/B/.waits-for-verify" 2> /dev/null)" "$loop/B/.waits-for-verify"
check "sweep: so the next wait starts anew" "$(code waits lock "$loop" verify A "$state" 5)" 3
waits unlock "$loop" verify C > /dev/null
mkdir "$loop/locks/verify" "$loop/locks/merge"; touch -t 202001010000 "$loop/locks/verify"
check "sweep: a lock without an owner, once it is old" "$(waits sweep "$loop") $(cd "$loop/locks" && echo *)" "SWEPT verify without an owner conductor merge"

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
# Two sessions at the same moment. A session is the first ancestor that is no shell, so each gets one with another name.
ln -s "$(command -v bash)" "$tmp/bin/session"
session() { "$tmp/bin/session" -c 'LOOP_WAIT_SECONDS=1 "$@"; echo $?' x "$SH" "$here/loop-wait.sh" conductor "$loop" > "$1"; }
for try in "with a dead owner" "with no owner"; do
  if [ "$try" = "with no owner" ]; then rm -r "$loop/locks/conductor"; else echo "pid=$other start=$start since=x" > "$loop/locks/conductor/owner"; fi
  session "$tmp/first" & session "$tmp/second" & wait
  check "conductor: two at once, $try" "$(cat "$tmp/first" "$tmp/second" | sed 's/^CONDUCTOR ta.*/CONDUCTOR has it/; s/busy .*/busy/' | sort | flat)" "0;3;CONDUCTOR busy;CONDUCTOR has it"
done
if [ -r /proc/self/stat ]; then
  sh -c 'sleep 0.5 & echo $! > "$1"; exec sleep 4' sh "$tmp/pid" & parent=$!
  sleep 0.2; ended=$(cat "$tmp/pid"); echo "pid=$ended start=$(sed 's/.*) //' "/proc/$ended/stat" | cut -d ' ' -f 20) since=x" > "$loop/locks/conductor/owner"
  sleep 0.8
  check "conductor: owner has ended, but its parent has not noticed" "$(grep -c ') Z ' "/proc/$ended/stat") $(waits conductor "$loop")" "1 CONDUCTOR taken-over"
  kill $parent; wait $parent 2>/dev/null
fi
waits conductor "$loop" > /dev/null
check "release: my own" "$(waits release "$loop"; ls "$loop/locks")" "CONDUCTOR released
merge"
check "release: none" "$(waits release "$loop"; echo $?)" "CONDUCTOR not yours
0"
sleep 30 & other=$!
start=$(if [ -r "/proc/$other/stat" ]; then sed 's/.*) //' "/proc/$other/stat" | cut -d ' ' -f 20; else ps -o lstart= -p "$other" | tr -s ' ' '_'; fi)
mkdir "$loop/locks/conductor"; echo "pid=$other start=$start since=x" > "$loop/locks/conductor/owner"
check "release: another session's" "$(waits release "$loop"; ls "$loop/locks/conductor")" "CONDUCTOR not yours
owner"
kill "$other"; wait "$other" 2>/dev/null
control() { printf '%s\n' "$@" > "$loop/control.md"; }
rm -f "$loop/control.md"
check "may: no control file" "$(waits may "$loop" A push "$state") $(waits may "$loop" A merge "$state")" "MAY yes MAY yes"
control 'Hold: merge'
check "may: a held merge leaves the push free" "$(waits may "$loop" A push "$state")" "MAY yes"
is RUNNING "$stamp"
check "may: held, and says that the worker is alive" "$(waits may "$loop" A merge "$state"; echo $?; grep -c '^Updated: 20' "$state")" "MAY waiting: control.md holds every merge
3
1"
control 'Hold: push' 'Except: B, A.backend'
check "may: a held push holds the merge too" "$(code waits may "$loop" A push "$state") $(code waits may "$loop" A merge "$state")" "3 3"
check "may: excepted units go on, by their whole name" "$(waits may "$loop" B push "$state") $(waits may "$loop" A.backend merge "$state")" "MAY yes MAY yes"
(sleep 0.5; control 'Hold: none') &
check "may: released while it waits" "$(LOOP_WAIT_CALL_SECONDS=20 waits may "$loop" A push "$state")" "MAY yes"
wait
control 'Hold: none' 'Merge: outside'
check "may: somebody else merges" "$(waits may "$loop" A push "$state") $(waits may "$loop" A merge "$state")" "MAY yes MAY outside"
control 'Hold: everything'; check "may: an unknown hold is no permission" "$(code waits may "$loop" A push "$state")" 2
control 'Merge: them'; check "may: an unknown merger is no permission" "$(code waits may "$loop" A merge "$state")" 2
check "may: unknown step" "$(code waits may "$loop" A deploy "$state")" 2

outside() { # what github gets, or nothing; minutes; control file
  rm -rf "$GH"; mkdir "$GH"
  # shellcheck disable=SC2086
  [ -z "$1" ] || github $1
  PATH=$tmp/bin:$PATH waits merged A o/r 7 "${2-1}" ${3+"$3"}
}
check "merged: with the commit it has now" "$(outside 'MERGED UNKNOWN abc123')" "MERGE-POLL A merged abc123"
check "merged: without a merge commit" "$(outside 'MERGED UNKNOWN')" "MERGE-POLL A merged head123"
check "merged: closed" "$(outside 'CLOSED UNKNOWN')" "MERGE-POLL A closed"
check "merged: errors" "$(outside '')" "MERGE-POLL A error"
check "merged: timeout" "$(outside 'OPEN MERGEABLE' 0)" "MERGE-POLL A timeout"
(sleep 0.6; github MERGED UNKNOWN def456) &
check "merged: waits while it is open" "$(outside 'OPEN MERGEABLE')" "MERGE-POLL A merged def456"
wait
check "merged: a conflict, read twice" "$(outside 'OPEN CONFLICTING') $(grep -c '' "$GH/views")" "MERGE-POLL A conflict 2"
control 'Merge: outside'
check "merged: somebody else still merges" "$(outside 'OPEN CONFLICTING' 1 "$loop/control.md")" "MERGE-POLL A conflict"
(sleep 0.6; control 'Merge: run') &
check "merged: the run merges again" "$(outside 'OPEN MERGEABLE' 1 "$loop/control.md")" "MERGE-POLL A run"
wait; rm "$loop/control.md"
check "merged: the control file is gone" "$(outside 'OPEN MERGEABLE' 1 "$loop/control.md")" "MERGE-POLL A run"
check "merged: merged counts first" "$(outside 'MERGED UNKNOWN abc123' 1 "$loop/control.md")" "MERGE-POLL A merged abc123"

asked() { printf '%s\n' '# A' 'Status: PARKED' '' '## Question' 'Kind: question' 'Text: which?' "$@" > "$state"; }
asked 'Answer:'; check "answered: nobody has yet" "$(waits answered A "$state" 0)" "ANSWER-TIMEOUT A"
asked 'Answer: (a)'; (sleep 2; asked 'Answer: (a)' 'Answered: user, 2026-01-01T00:00:00Z') &
check "answered: an answer counts only with the line that says whose it is" "$(s=$(date +%s); waits answered A "$state" 1; [ $(($(date +%s) - s)) -ge 1 ] && echo waited)" "ANSWERED A
waited"
wait
asked 'Answer: go on' 'Answered: no answer in time, 2026-01-01T00:00:00Z'; check "answered: the time limit counts once it is recorded" "$(waits answered A "$state" 1)" "ANSWERED A"
check "answered: no such file" "$(code waits answered A "$tmp/none")" 2
# The skill sets the time in one line, and the documentation repeats it. Lines about older versions don't count.
limits() { grep -rhE 'criteri(on|a)|repair after' "$@" | grep -v 'before version' | grep -oE '[0-9]+ min' | sort | uniq -c | awk '{ print $2, ($1 > 1 ? "often" : "once") }'; }
check "criterion wait: set once in the skill" "$(limits "$here/../skills/coder-loop")" "33 once"
check "criterion wait: the documentation names the same time" "$(limits "$here/../docs")" "33 often"

other_run=$tmp/other-run; mkdir -p "$other_run/locks/conductor"
answer=Approve approved=2026-01-01T00:00:00Z
rows() { printf '%s\n' '# Loop state' '' "Approved at: $approved" '' 'Q1: x' 'Q2: Revise: less' 'Q1: x' "Q2: $answer" '' '| Unit | Lane | Blockers | Base | Stage | Status |' '|---|---|---|---|---|---|' "$@" '' '## Decisions' '| 1 | q | o | c | RUNNING |' > "$other_run/.loop-state.md"; }
rows '| A | x | none | m | 6 Ship | MERGED |' '| B | x | none | m | - | SKIPPED |'
check "after: finished, without a living session" "$(waits after "$other_run")" "AFTER finished"
rows '| A | x | none | m | 6 Ship | MERGED |' '| B | x | none | m | 1 Implement, waits: answer | PARKED |' '| C | x | B | m | - | PENDING |'
check "after: stopped, with what is open" "$(waits after "$other_run")" "AFTER stopped: B C"
answer=Cancel approved=pending; rows '| A | x | none | m | - | READY |'
check "after: cancelled at launch" "$(waits after "$other_run")" "AFTER finished"
answer='' approved=pending; rows '| A | x | none | m | - | READY |'
check "after: nobody approved it" "$(waits after "$other_run")" "AFTER not started"
answer=Approve approved=2026-01-01T00:00:00Z; rows '| A | x | none | m | - | READY |'
sed 's/| Base | Stage/| Base | More | Stage/; s/| m | -/| m | x | -/' "$other_run/.loop-state.md" > "$tmp/moved" && mv "$tmp/moved" "$other_run/.loop-state.md"
check "after: a table with another column" "$(waits after "$other_run")" "AFTER stopped: A"
sleep 3 & other=$!
start=$(if [ -r "/proc/$other/stat" ]; then sed 's/.*) //' "/proc/$other/stat" | cut -d ' ' -f 20; else ps -o lstart= -p "$other" | tr -s ' ' '_'; fi)
echo "pid=$other start=$start since=x" > "$other_run/locks/conductor/owner"; rows '| A | x | none | m | 6 Ship | MERGED |'
check "driven: a living session" "$(waits driven "$other_run" | cut -d " " -f 1,2)" "DRIVEN yes"
check "driven: with the time" "$(waits driven "$other_run" | grep -c " $(date -u +%Y-%m-%dT%H):.*Z\$")" 1
check "driven: another process has the number" "$(sed -i.bak "s/start=[^ ]*/start=x/" "$other_run/locks/conductor/owner"; waits driven "$other_run" | cut -d " " -f 1,2; mv "$other_run/locks/conductor/owner.bak" "$other_run/locks/conductor/owner")" "DRIVEN no"
check "after: waits for the session that drives it" "$(s=$(date +%s); waits after "$other_run"; [ $(($(date +%s) - s)) -ge 1 ] && echo waited)" "AFTER finished
waited"
wait "$other" 2>/dev/null
waits conductor "$other_run" > /dev/null
check "after: a run that was released, while its session lives" "$(waits driven "$other_run" | cut -d ' ' -f 2; waits release "$other_run"; waits driven "$other_run" | cut -d ' ' -f 2; waits after "$other_run")" "yes
CONDUCTOR released
no
AFTER finished"
check "after: no run there" "$(code waits after "$tmp/none")" 2
check "loop-wait: unknown command" "$(code waits push)" 2

# ---- issue-read.sh, with a stand-in for gh that answers from JSON files
if ! command -v python3 >/dev/null; then echo "issue-read.sh was not tested: the stand-in for gh needs python3"; else
export GH_DATA=$tmp/issues-github
issues() { PATH=$here/../tests/fixtures/bin:$PATH "$SH" "$here/issue-read.sh" "$@"; }
says() { PATH=$here/../tests/fixtures/bin:$PATH GH_USER=$1 gh issue comment "$2" --body "$3" >/dev/null; }
tally=example-org/tally at=https://github.com/example-org/tally/issues
"$here/../tests/fixtures/make-issues-repo.sh" "$tmp/issues" >/dev/null; cd "$tmp" || exit 1
head=$(git -C issues rev-parse HEAD)
check "issues: the repository" "$(issues repo issues | tr '\n' ' ')" "repo=$tally branch=main commit=$head current=yes "
git -C issues checkout -qb work && git -C issues commit -q --allow-empty -m work
check "issues: another branch is checked out" "$(issues repo issues | sed -n 's/^commit=//p')" "$head"
sed -i.bak "s/$head/1234567890123456789012345678901234567890/" "$GH_DATA/repo.json"
check "issues: a checkout behind GitHub" "$(issues repo issues | tail -n 2 | tr '\n' ' ')" "commit=$head current=no, GitHub has 1234567890123456789012345678901234567890 "
mv "$GH_DATA/repo.json.bak" "$GH_DATA/repo.json"
# A copy of the data in which the newest brief of issue 1 is comment 101, and 120 more issues are open.
cp -R "$GH_DATA" "$tmp/many"
python3 - "$tmp/many/issues.json" <<'PY'
import json, sys
issues = json.load(open(sys.argv[1]))
texts = ["Me too."] * 100 + ["## Brief: ready to start\n\non the second page"]
issues[0]["comments"] = [{"id": 5000 + n, "author": "mara", "created": "2026-12-03T10:00:00Z", "body": text} for n, text in enumerate(texts)]
issues += [dict(issues[1], number=number, comments=[]) for number in range(12, 132)]
json.dump(issues, open(sys.argv[1], "w"))
PY
command -v jq >/dev/null || echo "the filters of issue-read.sh were not tested: no jq"
for GH_NO_JQ in 1 ''; do # without jq, then with it where it is installed, to try the filters themselves
  [ -n "$GH_NO_JQ" ] || command -v jq >/dev/null || continue
  export GH_NO_JQ
  check "issues: new ones" "$(issues new $tally | tr '\n' '|')" "done 11: ready, by jon on 2026-12-02, comments since then: 1|new 10|done 9: ready, by mara on 2026-12-02, comments since then: 1|new 7|new 6|new 5|new 4|new 3|new 2|new 1|rest=0|"
  check "issues: a limit" "$(issues new $tally 2 | grep -v '^done' | tr '\n' ' ')" "new 10 new 7 rest=6 "
  check "issues: a brief" "$(issues brief $tally 9 | sed -n '1,3p;5p' | cut -c 1-80)" "brief=$at/9#issuecomment-901
author=mara
date=2026-12-02T10:00:00Z
**Now:** \`add --date 2026-1-5\` stores the date as typed, and \`list\` sorts it aft"
  check "issues: a stranger's brief" "$(issues brief $tally 10)" "ignored=$at/10#issuecomment-1000 by pim: its author has no write access
brief=none"
  check "issues: the newest that counts" "$(issues brief $tally 11 | sed -n '1,3p')" "ignored=$at/11#issuecomment-1102 by pim: its author has no write access
brief=$at/11#issuecomment-1101
author=jon"
  check "issues: no carriage returns" "$(issues brief $tally 11 | tr -cd '\r' | wc -c | tr -d ' ')" 0
  check "issues: no brief" "$(issues brief $tally 1)" "brief=none"
  check "issues: more than one page of comments" "$(GH_DATA=$tmp/many issues brief $tally 1 | tail -n 1)" "on the second page"
  check "issues: more than one page of issues" "$(GH_DATA=$tmp/many issues new $tally 2 | tail -n 1)" "rest=128"
done
touch "$GH_DATA/no-push"
check "issues: rights that can't be seen" "$(issues brief $tally 9 | tr '\n' ' ')" "ignored=$at/9#issuecomment-901 by mara: you may not see whether its author has write access brief=none "
rm "$GH_DATA/no-push"
check "issues: only reads" "$(grep -vc '^read' "$GH_DATA/log")" 0
says jon 1 '## Triage: information needed'; says mara 2 '## Triage: a maintainer decides'; says jon 3 '## Triage: no change planned  '
says pim 4 '## Triage: no change planned'; says triager 5 '## Brief: ready to start'; says mara 6 '> ## Brief: ready to start'; says mara 7 '## Brief: ready to start now'
says ulla 1 'Here it is.'
check "issues: every outcome" "$(issues new $tally | sed 's/ on [0-9-]*,/,/' | grep -E '^(new|done [123]:)' | tr '\n' '|')" "new 10|new 7|new 6|new 5|new 4|done 3: declined, by jon, comments since then: 0|done 2: needs a person, by mara, comments since then: 0|done 1: needs information, by jon, comments since then: 1|"
check "issues: a later brief replaces it" "$(says mara 9 '## Brief: ready to start
second'; issues brief $tally 9 | tail -n 1)" second
for file in "$here/issue-read.sh" "$here/../skills/coder-triage/SKILL.md"; do
  check "issues: the first lines in ${file##*/}" "$(grep -ohE "#+ *(Brief|Triage):[^\`']*" "$file" | LC_ALL=C sort -u)" "## Brief: ready to start
## Triage: a maintainer decides
## Triage: information needed
## Triage: no change planned"
done
check "issues: no such issue" "$(code issues brief $tally 99) $(code issues brief other/thing 1) $(code issues new other/thing)" "1 1 1"
check "issues: no such folder" "$(code issues repo "$tmp/none")" 1
touch "$GH_DATA/signed-out"
check "issues: not signed in" "$(code issues repo issues) $(code issues new $tally) $(code issues brief $tally 9)" "1 1 1"
check "issues: the reason" "$(issues new $tally 2>&1 | grep -c 'gh auth login')" 1
mkdir "$tmp/no-gh"
check "issues: no gh" "$(PATH=$tmp/no-gh "$(command -v "$SH")" "$here/issue-read.sh" new $tally 2>&1)" "issue-read: gh is not installed"
# shellcheck disable=SC2086
check "issues: wrong calls" "$(for call in "" "repo" "new" "new $tally x" "new $tally 1 2" "new tally" "new a/b/c" "new ../b" "brief $tally" "brief $tally 1x" "brief $tally?x 1" "close $tally 1"; do
  code issues $call; done | sort -u)" 2
fi

# ---- audit-run.sh
audit() { "$SH" "$here/audit-run.sh" "$@"; }
audits=$HOME/.local/state/sergios-tech/audits
opened() { audit open "$@" > "$tmp/opened"; run=$(sed -n 's/^run=//p' "$tmp/opened"); }
said() { grep -E "$1" "$tmp/opened" | flat; }
why_not() { audit open "$@" 2>&1 | sed 's/^audit-run: //' | flat; echo " $(code audit open "$@")"; }
mkdir -p "$tmp/my shed/src/ui" "$tmp/my shed/lib/node_modules/x" "$tmp/my shed/docs" "$tmp/my shed/test"; cd "$tmp/my shed" || exit 1
git init -q
printf 'def lend(tool):\n    if tool.free:\n\ttool.free =  False\n    return tool\n' > src/lend.py
printf 'import lend\nassert True\n' > test/test_lend.py; printf 'one\ntwo\n' > 'src/a b.py'
printf '<form>\n' > src/ui/page.html; printf 'x\n' > src/ui/page.ts; printf 'x\n' > src/ui/page.spec.ts
printf '\0\1' > logo.png; : > empty.py; ln -s src/lend.py link; echo x > lib/node_modules/x/i.js; echo x > yarn.lock; echo x > LICENSE
printf '# Rules\n' > docs/rules.md; printf '// Code generated by a tool. DO NOT EDIT.\nx\n' > src/made.go; printf 'x,y\n' > table.csv
awk 'BEGIN { for (i = 0; i < 12; i++) print "x"; print "// is this generated? do not edit" }' > src/late.js
git add -A; git commit -qm one
opened --all; first=$run
check "audit: a run of the whole project" "$(said '^(scope|files|lines|topics|state|readers)=')" "scope=the whole project;files=7;lines=24;topics=correctness state performance security structure errors tests accessibility;state=new;readers=1"
check "audit: what is left out, and why" "$(said '^SKIPPED')" "SKIPPED 1 binary: logo.png;SKIPPED 1 data: table.csv;SKIPPED 1 empty: empty.py;SKIPPED 1 generated: src/made.go;SKIPPED 1 link: link;SKIPPED 1 lock file: yarn.lock;SKIPPED 1 third-party: lib/node_modules/x/i.js;SKIPPED 2 document: LICENSE, docs/rules.md"
check "audit: documents to read, without the license" "$(said '^(DOCUMENTS|NEXT)')" "DOCUMENTS docs/rules.md ;NEXT read r1"
check "audit: the list of a reader" "$(flat < "$run/units/r1.txt")" "Topics: correctness state performance security structure errors tests accessibility;2	src/a b.py	-;13	src/late.js	-;4	src/lend.py	-;1	src/ui/page.html	-;1	src/ui/page.spec.ts	-;1	src/ui/page.ts	-;2	test/test_lend.py	-"
check "audit: the checkout is as it was" "$(git status --porcelain)" ""
opened src; check "audit: a folder" "$(said '^(scope|files|state)=')" "scope=src;files=6;state=new"
opened "$tmp/my shed/src/ui/" ./src/lend.py; check "audit: several paths" "$(said '^(scope|files)=')" "scope=src/lend.py, src/ui;files=4"
opened src/made.go; check "audit: a file that is named is never left out" "$(said '^(files|SKIPPED)')" "files=1"
opened --dir src lend.py; check "audit: relative to --dir" "$(said '^scope=')" "scope=src/lend.py"
opened src/lend.py; check "audit: no screens" "$(said '^left_out=')" "left_out=accessibility (no screens found in these files)"
opened src/lend.py --topics accessibility,tests; check "audit: chosen topics" "$(said '^(topics|left_out)=')" "topics=tests accessibility"
check "audit: no such path" "$(why_not nope)" "no such file or folder in the checkout: nope 2"
check "audit: one path of two is wrong" "$(why_not src srv)" "no such file or folder in the checkout: srv 2"
mkdir void; check "audit: an empty folder" "$(why_not void)" "git knows no file in void: it is empty or ignored 2"
check "audit: only what nobody has to read" "$(why_not lib)" "nothing to audit in lib: it holds only 1 x third-party 3"
check "audit: nothing changed" "$(why_not)" "nothing changed since main; name a path or --all to audit code as it is 3"
check "audit: unknown base" "$(why_not --base nope)" "no such ref: nope 2"
check "audit: unknown topic" "$(why_not --topics speed)" "unknown topic speed; there are correctness, state, performance, security, structure, errors, tests, accessibility 2"
# shellcheck disable=SC2086
check "audit: wrong calls" "$(for bad in '--fix' '--min' '--min urgent' '--top x' '--all src' '--all --base main' 'src --base main' '--dir /'; do set -- $bad; code audit open "$@"; done | flat)" "2;2;2;2;2;2;2;2"
check "audit: a wrong call leaves nothing" "$(find "$audits" -name '.new*')" ""

# Answers of readers
answer() { printf '%b' "$2" > "$run/answers/$1.md"; audit check "$run" "$1" | flat; }
finding() { printf '%s' "## $1. $2\nTOPIC: $3\nWHERE: $4\nCODE: $5\nGOES WRONG: a -> b\nREPAIR: do it\n"; }
all='\n## Files\nREAD: src/a b.py, src/late.js, `src/lend.py`, src/ui/page.html\nREAD: src/ui/page.spec.ts, src/ui/page.ts\n'
opened --all
check "audit: goes on with the same code" "$(said '^(state|run)=')" "run=$first;state=resumed"
check "answer: none yet" "$(audit check "$run" r1; code audit check "$run" r1)" "PROBLEM r1: no answer yet
1"
check "answer: good" "$(answer r1 "$(finding 1 'Lends twice' state src/lend.py:3 'tool.free = False')$(finding 2 'No loop' correctness '`src/late.js:13`' '`// is this generated?`')$all\nREAD: test/test_lend.py\n")" "OK r1"
check "answer: with markup" "$(answer r1 "## 1. **Lends twice**\n- **TOPIC:** state\n- **WHERE:** \`src/lend.py:2-4\`\n- **CODE:** \`tool.free = False\`\n- **GOES WRONG:** a\n  -> b\n- **REPAIR:**\n\`\`\`\n## 9. no heading\nREAD: no field\n\`\`\`\n$all\nREAD: test/test_lend.py\n")" "OK r1"
check "answer: nothing found, one file not read" "$(answer r1 "No findings.\n$all\nNOT READ: test/test_lend.py: it is too long\n")" "OK r1"
check "answer: a file is missing" "$(answer r1 "No findings.\n$all")" "PROBLEM r1: neither under READ nor under NOT READ: test/test_lend.py"
check "answer: a longer path does not stand for a file" "$(answer r1 "No findings.\n$all\nNOT READ: test/test_lend.python: too long\n")" "PROBLEM r1: neither under READ nor under NOT READ: test/test_lend.py"
check "answer: not read, without a reason" "$(answer r1 "No findings.\n$all\nNOT READ:\n- \`test/test_lend.py\`\n")" "OK r1"
check "answer: says nothing about the files" "$(answer r1 "No findings." | cut -c 1-66)" "PROBLEM r1: neither under READ nor under NOT READ: src/a b.py, src"
all="$all\nREAD: test/test_lend.py\n"
check "answer: another line" "$(answer r1 "$(finding 1 a state src/lend.py:1 'tool.free = False')$all")" "PROBLEM r1: finding 1: the quoted code is on line 3 of src/lend.py, not on 1"
check "answer: invented code" "$(answer r1 "$(finding 1 a state src/lend.py:1 'tool.lost = True')$all")" "PROBLEM r1: finding 1: the quoted code is nowhere in src/lend.py"
check "answer: invented file" "$(answer r1 "$(finding 1 a state src/lent.py:1 x)$all")" "PROBLEM r1: finding 1: no file src/lent.py"
where="PROBLEM r1: finding 1: WHERE needs one path:line and nothing after it; more places go under ALSO"
check "answer: text after the line" "$(answer r1 "$(finding 1 a state '`src/lend.py:3` (in lend)' 'tool.lost = True')$all") $(answer r1 "$(finding 1 a state 'src/lent.py:1, 2' x)$all")" "$where $where"
check "answer: incomplete" "$(answer r1 "## 1. a\nTOPIC: taste\nWHERE: src/lend.py\nCODE:\n$all")" "PROBLEM r1: finding 1: CODE is missing;PROBLEM r1: finding 1: GOES WRONG is missing;PROBLEM r1: finding 1: REPAIR is missing;PROBLEM r1: finding 1: TOPIC is one of: correctness state performance security structure errors tests accessibility;$where"
check "answer: a number twice" "$(answer r1 "$(finding 1 a state src/lend.py:2 tool.free)$(finding 1 b state src/lend.py:2 tool.free)$all" | cut -d ';' -f 1)" "PROBLEM r1: finding 1: the number is used twice"
check "answer: a faulty one is asked for again" "$(audit next "$run" | tail -1)" "NEXT read r1"
check "answer: of nobody" "$(code audit check "$run" r9) $(code audit check "$run" c1)" "2 2"

# From candidates to the report
ids() { for n in 1 2 3 4 5 6 7 8; do finding "$n" "Claim $n" state "src/late.js:$((9 - n))" x; done; }
answer r1 "$(ids)$all" > /dev/null
check "next: shows the candidates" "$(audit next "$run" | sed -n '1p;2p;$p' | flat)" "DONE r1: 8 candidates;r1.1 [state] src/late.js:8 Claim 1;NEXT merge"
merge() { printf '%b' "$1" > "$run/merge.txt"; audit next "$run" | flat; }
check "merge: a candidate is missing, others are unknown or named twice" "$(merge '1 = r1.1 r1.2\n2 = r1.2 r1.9\ndrop r1.3\n4 = r1.4, r1.5\nr1.7 too\n5 = r1.8\n')" "DONE r1: 8 candidates;PROBLEM merge.txt: r1.2: is named twice;PROBLEM merge.txt: r1.9: no such candidate;PROBLEM merge.txt: r1.3: dropped without a reason;PROBLEM merge.txt: not understood: r1.7 too;PROBLEM merge.txt: r1.6: is missing;PROBLEM merge.txt: r1.7: is missing;NEXT merge"
check "merge: good" "$(merge '1 = r1.1 r1.2\n2: r1.3\ndrop r1.6: no trigger\n3 = r1.4 r1.7\n4 = r1.5\ndrop r1.8 (twice)\n')" "DONE r1: 8 candidates;NEXT check c1"
check "merge: a claim names all places, not its author" "$(grep -A 5 '^## 1' "$run/claims/c1.md" | flat)" "## 1. Claim 1;TOPIC: state;WHERE: src/late.js:8;CODE: x;GOES WRONG: a -> b;ALSO: src/late.js:7"
check "merge: seven claims are for two checkers" "$(merge '1 = r1.1\n2 = r1.2\n3 = r1.3\n4 = r1.4\n5 = r1.5\n6 = r1.6\n7 = r1.7\ndrop r1.8: no trigger\n' | sed 's/.*;//') $(sed -n 's/^## \([0-9]*\).*/\1/p' "$run"/claims/*.md | flat)" "NEXT check c1 c2 7;6;5;4;3;2;1"
verdict() { printf '%s' "## $1\nVERDICT: $2\nSEVERITY: $3\nPROBLEM: Problem $1\nPLACES: ${4-src/late.js:1}\nEVIDENCE: src/late.js:1 does it\nREPAIR: mend it\n"; }
rejected() { printf '%s' "## $1\nVERDICT: REJECTED\nEVIDENCE: src/late.js:2 stops it\n"; }
judge_as() { printf '%b' "$2" > "$run/verdicts/$1.md"; audit check "$run" "$1" | flat; }
check "verdict: incomplete" "$(judge_as c2 '## 1\nVERDICT: maybe\n') $(judge_as c2 '## 2\nVERDICT: REJECTED\n')" "PROBLEM c2: claim 1: VERDICT is CONFIRMED, PLAUSIBLE or REJECTED PROBLEM c2: claim 1: VERDICT is missing"
check "verdict: without proof" "$(judge_as c2 "$(verdict 1 CONFIRMED bad | sed 's/src\/late.js:1 does/it does/')")" "PROBLEM c2: claim 1: EVIDENCE names no path:line, so it is not CONFIRMED;PROBLEM c2: claim 1: SEVERITY is critical, high, medium or low"
check "verdict: many places need a way to prevent them" "$(judge_as c2 "$(verdict 1 CONFIRMED low 'a:1, b:2, c:3')")" "PROBLEM c2: claim 1: PREVENT is missing"
check "verdict: good" "$(judge_as c2 "$(verdict 1 '**CONFIRMED**' low 'a:1, b:2, c:3')PREVENT: a lint rule\n")" "OK c2"
judge_as c1 "$(verdict 5 PLAUSIBLE high)$(verdict 4 CONFIRMED critical)$(verdict 3 CONFIRMED critical)$(rejected 2)$(rejected 6)$(rejected 7)" > /dev/null
check "next: all is checked" "$(audit next "$run" | tail -1)" "NEXT report"
echo 'Checked by hand.' > "$run/notes.md"
check "next: names earlier notes" "$(audit next "$run" | tail -2 | flat)" "NOTES there are some from an earlier session: $run/notes.md;NEXT report"
check "report: counts, worst first" "$(audit report "$run" | flat)" "REPORT $run/report.md;1. critical, confirmed, state, src/late.js:5: Problem 4;2. critical, confirmed, state, src/late.js:6: Problem 3;3. high, plausible, state, src/late.js:4: Problem 5;4. low, confirmed, state, src/late.js:8: Problem 1;DISPROVED 3, DROPPED 1, READERS 1, LOTS CHECKED 2;DEEP REVIEW FINDINGS (2 critical, 1 high, 0 medium, 1 low)"
check "report: its parts" "$(grep '^## ' "$run/report.md" | flat)" "## Blocks a release;## Findings, worst first;## Claims that a check disproved;## Dropped without a check;## Who covered what;## Not covered;## Notes"
check "report: a repeated mistake" "$(grep -E '^\*\*(Places|To prevent)' "$run/report.md" | flat)" "**Places (3):** a:1, b:2, c:3;**To prevent it:** a lint rule"
check "report: ends with the result" "$(tail -1 "$run/report.md")" "DEEP REVIEW FINDINGS (2 critical, 1 high, 0 medium, 1 low)"
shorter() { audit open --all "$@" > /dev/null; audit report "$run" | grep -E '^([0-9]|HIDDEN|DEEP)' | cut -c 1-60 | flat; }
check "report: --min hides, and says so" "$(shorter --min high | sed 's/.*;H/H/')" "HIDDEN 1 more not listed (1 low), because of --min high.;DEEP REVIEW FINDINGS (2 critical, 1 high, 0 medium, 1 low)"
check "report: --top never hides a critical one" "$(shorter --top 1)" "1. critical, confirmed, state, src/late.js:5: Problem 4;2. critical, confirmed, state, src/late.js:6: Problem 3;HIDDEN 2 more not listed (1 high, 1 low), because of --top 1;DEEP REVIEW FINDINGS (2 critical, 1 high, 0 medium, 1 low)"
cp "$run/merge.txt" "$tmp/merge.txt"; echo '8 = r1.8' > "$run/merge.txt"; sed '/^drop/d' "$tmp/merge.txt" >> "$run/merge.txt"
check "report: a candidate that was merged later and not checked" "$(audit report "$run" | tail -1)" "DEEP REVIEW INCOMPLETE (the claims were not given out after the last merge; so far 2 critical, 1 high, 0 medium, 1 low)"
mv "$tmp/merge.txt" "$run/merge.txt"
mv "$run/verdicts/c1.md" "$tmp/c1.md"
check "report: a missing checker makes it incomplete" "$(audit report "$run" | tail -1)" "DEEP REVIEW INCOMPLETE (no usable answer from checker c1; so far 0 critical, 0 high, 6 medium, 1 low)"
check "report: nothing left to find" "$(answer r1 "No findings.\n$all") $(rm "$run/merge.txt" "$run"/claims/*; audit next "$run" | tail -1) $(audit report "$run" | tail -1)" "OK r1 NEXT report DEEP REVIEW PASS"
answer r1 "No findings.\n$(printf '%s' "$all" | sed 's/READ: test/NOT READ: test/')" > /dev/null
check "report: a file nobody read" "$(audit report "$run" | tail -1)" "DEEP REVIEW INCOMPLETE (1 files not read; so far 0 critical, 0 high, 0 medium, 0 low)"

answer r1 "No findings.\n$all" > /dev/null; mkdir "$tmp/bad-git"
printf '#!/bin/sh\ncase " $* " in *" add -A "*) echo "no permission" >&2; exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v git)" > "$tmp/bad-git/git"; chmod +x "$tmp/bad-git/git"
bad_git() { PATH=$tmp/bad-git:$PATH "$SH" "$here/audit-run.sh" "$@" 2>/dev/null; }
check "code can't be compared with the start" "$(bad_git next "$run"; code bad_git next "$run") $(bad_git report "$run" | tail -1)" "2 DEEP REVIEW INCOMPLETE (the code could not be compared with that at the start; so far 0 critical, 0 high, 0 medium, 0 low)"
answer r1 "No findings.\n$(printf '%s' "$all" | sed 's/READ: test/NOT READ: test/')" > /dev/null

# Reports in the project, other code, and changes
opened --all --out docs/audit.md; head -1 "$run/report.md" > docs/audit.md
check "out: a report in the project is no change" "$(audit next "$run" | tail -1) $(audit open --all | grep -E '^(run|state|files)=' | flat)" "NEXT report run=$first;files=7;state=resumed"
check "out: an earlier report may be replaced" "$(audit open --all --out docs/audit.md | grep '^out=')" "out=$tmp/my shed/docs/audit.md"
check "out: another file may not" "$(audit open --all --out docs/rules.md | grep '^out=')" "out=$tmp/my shed/docs/rules-2.md"
check "out: relative to where it was called" "$(cd "$tmp" && audit open --all --dir "my shed" --out new.md | grep '^out=')" "out=$tmp/new.md"
rm docs/audit.md; echo x >> src/late.js; echo x > new.js
check "code changed: during the audit" "$(audit next "$run" | flat) $(audit report "$run" | tail -1)" "MOVED since the audit began: 2 files changed: new.js, src/late.js;NEXT report DEEP REVIEW INCOMPLETE (the code moved during the audit, 2 files changed: new.js, src/late.js; 1 files not read; so far 0 critical, 0 high, 0 medium, 0 low)"
opened --all; check "code changed: starts again and says why" "$(said '^(files|state|NEXT)')" "files=8;state=started again, because the code differs from the last audit of this scope: 2 files changed: new.js, src/late.js;NEXT read r1"
opened; check "change: only what changed" "$(said '^(scope|files|state)=') $(cd "$run" && echo units/* change/*)" "scope=the change since main;files=2;state=new units/r1.txt change/change.patch change/files.txt change/scope.txt"
git stash -qu; echo more >> docs/rules.md
check "change: only documents" "$(why_not)" "nothing to audit in the change since main: it holds only 1 x document 3"
git checkout -q docs; git stash pop -q
git rm -q src/lend.py; opened --base main
check "change: a deleted file" "$(said '^files=') $(grep lend "$run/units/r1.txt")" "files=3 0	src/lend.py	deleted"
check "change: code of the old version" "$(answer r1 "$(finding 1 a state 'src/lend.py:3 (old)' 'tool.free = False')READ: new.js, src/late.js, src/lend.py\n") $(answer r1 "$(finding 1 a state 'src/lend.py:9 (old)' 'tool.free = False')READ: new.js, src/late.js, src/lend.py\n")" "OK r1 PROBLEM r1: finding 1: the quoted code is on line 3 of src/lend.py, not on 9"
answer r1 "$(finding 1 a state src/late.js:1 x)READ: new.js, src/late.js, src/lend.py\n" > /dev/null; merge '1 = r1.1\n' > /dev/null
check "change: needs an origin" "$(judge_as c1 "$(verdict 1 CONFIRMED high)")" "PROBLEM c1: claim 1: ORIGIN is missing"
judge_as c1 "$(verdict 1 CONFIRMED high)ORIGIN: already there\n" > /dev/null
check "change: an older defect is listed, not counted" "$(audit report "$run" | sed -n '2p;$p' | flat)" "OLDER high, confirmed, src/late.js:1: Problem 1;DEEP REVIEW PASS"
check "not a run" "$(code audit next "$tmp") $(code audit report "$audits/../x") $(code audit next "$audits/none") $(code audit) $(code audit push x)" "2 2 2 2 2"

# Many files: groups
mkdir "$tmp/big"; cd "$tmp/big" || exit 1; git init -q; mkdir -p a b tests
for n in 1 2 3 4 5 6 7 8 9; do echo "$n" > "a/m$n.js"; echo "$n" > "a/m$n.test.js"; echo "$n" > "b/n$n.py"; echo "$n" > "tests/test_n$n.py"; done
awk 'BEGIN { for (i = 0; i < 7000; i++) print "x" }' > b/long.py; echo x > b/o.py
opened --all
check "groups: how many" "$(said '^(readers|UNIT)')" "readers=6;UNIT g1: 18 files, 18 lines;UNIT g2: 1 files, 3000 lines;UNIT g3: 1 files, 3000 lines;UNIT g4: 15 files, 1014 lines;UNIT g5: 5 files, 5 lines;UNIT x: 38 files, 7037 lines: structure, across-files"
check "groups: no file is missing" "$(sed 1d "$run"/units/g*.txt | grep -v '^Topics' | cut -f 2 | sort -u | wc -l | tr -d ' ')" 38
check "groups: a test is with its subject" "$(for n in 1 5 9; do grep -l "b/n$n.py" "$run"/units/g*.txt | xargs grep -c "tests/test_n$n.py"; done | flat)" "1;1;1"
check "groups: a long file is shared out" "$(grep -h long.py "$run"/units/g*.txt | cut -f 3 | flat)" "lines 1-3000;lines 3001-6000;lines 6001-7000"
for g in g1 g2; do answer "$g" "No findings.\n## Files\nREAD: $(sed 1d "$run/units/$g.txt" | cut -f 2 | tr '\n' ',')\n" > /dev/null; done
opened --all; check "groups: goes on with those that are open" "$(said '^(state|DONE|NEXT)')" "state=resumed;DONE g1: 0 candidates;DONE g2: 0 candidates;NEXT read g3 g4 g5 x"
opened --all --topics structure; check "groups: only structure" "$(sed -n 1p "$run/units/g1.txt") $(sed -n 1p "$run/units/x.txt")" "Topics: structure Topics: structure across-files"
opened --all --topics tests,errors; check "groups: without structure" "$(sed -n 1p "$run/units/g1.txt") $(sed -n 1p "$run/units/x.txt")" "Topics: errors tests Topics: across-files"
check "answer: a topic nobody asked for" "$(answer x "$(finding 1 a security b/o.py:1 x)" | cut -d ';' -f 1)" "PROBLEM x: finding 1: TOPIC is one of: errors tests"
opened --all; check "groups: the reader across files need not read all" "$(answer x "No findings.\n## Files\nREAD: a/m1.js\n")" "OK x"
check "groups: but it says what it read" "$(answer x "I could not open the files.\n") $(answer x "No findings.\nREAD:\n")" "PROBLEM x: it names no file under READ or NOT READ PROBLEM x: it names no file under READ or NOT READ"

# ---- break-check.sh
export BREAK_CHECK_PAUSE=0
brk() { "$SH" "$here/break-check.sh" "$@"; }
files() { # every file and folder outside .git, with its mode and content
  # shellcheck disable=SC2012
  find . -name .git -prune -o -print | LC_ALL=C sort | while IFS= read -r f; do
    echo "$f $(ls -ld "$f" | cut -c 1-10) $([ ! -f "$f" ] || cksum < "$f")"
  done
  git status --porcelain; git diff --cached | cksum
}
one_line() { printf -- '--- a/%s\n+++ b/%s\n@@ -%s +%s @@\n-%s\n+%s\n' "$1" "$1" "$2" "$2" "$3" "$4" > "$tmp/patch"; } # file, line, old, new
judge() { # exit code, verdict, and anything that is not as it was
  local rc=0; brk "$@" > "$tmp/result" 2>&1 || rc=$?
  echo "$rc $(tail -1 "$tmp/result" | sed 's/:.*//')$([ "$(files)" = "$before" ] || echo ', files differ')$(ls -d .git/break-check .git/break-check.* > /dev/null 2>&1 && echo ', leftovers')"
}
with() { judge --patch "$tmp/patch" -- "$@"; }
gone() { local n=0; [ -n "$1" ] || { echo "which?"; return; }; while kill -0 "$1" 2>/dev/null && [ "$n" -lt 30 ]; do sleep 0.1; n=$((n + 1)); done; kill -0 "$1" 2>/dev/null || echo gone; }
wait_for() { local n=0; until [ -s "$1" ] || [ "$n" -ge 100 ]; do sleep 0.1; n=$((n + 1)); done; }

mkdir -p "$tmp/brk/src/deep" "$tmp/brk/only"; cd "$tmp/brk" || exit 1
git init -q
echo 'echo $(($1 + $2))' > add; chmod 777 add; echo 'a b' > 'src/deep/my file'; echo alone > only/one
printf 'one\r\ntwo\r\nthree\r\n' > crlf; printf 'one\ntwo' > no-end; ln -s add link; ln -s src/deep way; echo ignored > .gitignore
git add -A; git commit -qm one
echo '# staged' >> add; git add add; echo '# unstaged' >> add; echo new > new; chmod 600 new; echo secret > ignored; echo outside > ../outside
before=$(files)

one_line add 1 'echo $(($1 + $2))' 'echo $(($1 - $2))'
check "break: the command fails" "$(with false)" "0 NOTICED"
check "break: the command passes" "$(with true)" "1 NOT NOTICED"
check "break: the command sees it" "$(with sh -c 'sh ./add 5 3 | grep -x 8')" "0 NOTICED"
check "break: a program keeps its mode meanwhile" "$(with ./add 5 3; grep -cx 2 "$tmp/result")" "1 NOT NOTICED
1"
check "break: is shown" "$(grep -A 3 '^BREAK' "$tmp/result" | flat)" 'BREAK add;@@ -1 +1 @@;-echo $(($1 + $2));+echo $(($1 - $2))'
check "break: only the end of the output" "$(with sh -c 'i=0; while [ $i -lt 200 ]; do i=$((i + 1)); echo "line $i"; done; echo "expected 8" >&2; exit 1') $(grep -c '^line' "$tmp/result") $(grep -cx 'expected 8' "$tmp/result")" "0 NOTICED 59 1"
check "break: the command gets no input" "$(echo x | with sh -c '[ -z "$(cat)" ]')" "1 NOT NOTICED"
check "break: an unknown command" "$(with no-such-command)" "2 NOT RUN"
check "break: a command that can't be run" "$(with ./only/one)" "2 NOT RUN"
one_line 'src/deep/my file' 1 'a b' 'a  b'; check "break: a name with spaces" "$(with grep -qx 'a b' 'src/deep/my file')" "0 NOTICED"
one_line crlf 2 two TWO; check "break: CRLF" "$(with grep -q two crlf)" "0 NOTICED"
one_line no-end 2 two TWO; check "break: no line end at the end" "$(with grep -q two no-end)" "0 NOTICED"
one_line new 1 new old; check "break: a file git doesn't know" "$(with grep -q new new)" "0 NOTICED"
one_line ignored 1 secret open; check "break: an ignored file" "$(with grep -q secret ignored)" "0 NOTICED"
printf -- '--- a/add\n+++ b/add\n@@ -1,9 +1,7 @@\n-echo $(($1 + $2))\n+echo 0\n # staged\n # unstaged' > "$tmp/patch"
check "break: wrong line counts, no line end" "$(with sh -c 'sh ./add 5 3 | grep -x 8')" "0 NOTICED"
printf -- '--- /dev/null\n+++ b/made/here/x\n@@ -0,0 +1 @@\n+x\n--- a/only/one\n+++ /dev/null\n@@ -1 +0,0 @@\n-alone\n' > "$tmp/patch"
check "break: adds and deletes a file" "$(with sh -c '[ -f made/here/x ] && [ ! -e only ]')" "1 NOT NOTICED"
printf 'diff --git a/add b/moved/add\nsimilarity index 100%%\nrename from add\nrename to moved/add\n' > "$tmp/patch"
check "break: moves a file" "$(with sh -c '[ -f moved/add ] && [ ! -e add ]')" "1 NOT NOTICED"

# What the command does to the broken file
one_line add 1 'echo $(($1 + $2))' 'echo $(($1 - $2))'
check "command: writes to the file" "$(with sh -c 'echo more >> add; false') $(tail -1 "$(sed -n 's/^KEPT \(.*\): add as it was found.*/\1/p' "$tmp/result")")" "0 NOTICED more"
check "command: deletes it" "$(with sh -c 'mv add "$1/away"' sh "$tmp")" "1 NOT NOTICED"
check "command: makes a folder of it" "$(with sh -c 'mv add "$1/away"; mkdir add; echo x > add/x' sh "$tmp")" "1 NOT NOTICED"
check "command: makes a link of it" "$(with sh -c 'mv add "$1/away"; ln -s ../outside add' sh "$tmp") $(cat ../outside)" "1 NOT NOTICED outside"
# A file where the folder was: the second original has no place to go to.
stuck() { { cat "$tmp/patch"; printf -- '--- a/only/one\n+++ b/only/one\n@@ -1 +1 @@\n-alone\n+broken\n'; } > "$tmp/two"; brk --patch "$tmp/two" -- sh -c 'echo more >> add; rm -r only; echo x > only' > "$tmp/result" 2>&1; echo $?; }
kept_add() { sed -n 's/^KEPT \(.*\): add as it was found.*/\1/p' "$tmp/result" | while IFS= read -r f; do tail -1 "$f"; done; }
check "not put back: says so and names the other file that was kept" "$(stuck) $(grep -c '^NOT PUT BACK: only/one\. ' "$tmp/result") $(kept_add)" "2 1 more"
check "not put back: the original is still there" "$(cat "$(sed -n 's/^NOT PUT BACK: .* The original is //p' "$tmp/result")")" alone
echo later >> add; brk --restore > "$tmp/result" 2>&1; rc=$?
check "not put back: the next call says it too" "$rc $(grep -c '^NOT PUT BACK: only/one\. ' "$tmp/result") $(kept_add)" "2 1 later"
rm only; sed '$d' add > "$tmp/add"; cat "$tmp/add" > add
check "not put back: once there is room again" "$(judge --restore | sed 1q)" "0   only/one"

# Time limit, interrupts, hard kills
check "limit: a command that hangs and won't stop" "$(judge --timeout 1 --patch "$tmp/patch" -- sh -c 'sleep 60 & echo $! > "$1/child"; trap "" TERM; echo $$ > "$1/main"; while :; do sleep 1; done' sh "$tmp")" "3 TOO LONG"
check "limit: all it started is stopped" "$(gone "$(cat "$tmp/child")") $(gone "$(cat "$tmp/main")")" "gone gone"
check "a process left behind is stopped" "$(with sh -c 'sleep 60 & echo $! > "$1/child"' sh "$tmp") $(gone "$(cat "$tmp/child")")" "1 NOT NOTICED gone"
set -m # else a script in the background can't be interrupted
begin() { rm -f "$tmp/main"; "$SH" "$here/break-check.sh" --patch "$tmp/patch" -- sh -c 'echo $$ > "$1/main"; sleep 60' sh "$tmp" > "$tmp/result" 2>&1 & started=$!; wait_for "$tmp/main"; }
for signal in "INT 130" "TERM 143" "HUP 129"; do
  # A script that was itself started in the background may have to ignore INT, and so has all it starts.
  [ "$(code sh -c "kill -${signal% *} \$\$")" -ne 0 ] || continue
  begin; seen=$(sed -n 1p add); kill "-${signal% *}" "$started"; rc=0; wait "$started" 2>/dev/null || rc=$?
  check "interrupted: ${signal% *}" "$seen, $rc, $([ "$(files)" = "$before" ] && echo same) $(gone "$(cat "$tmp/main")") $(tail -1 "$tmp/result")" 'echo $(($1 - $2)), '"${signal#* }, same gone break-check: interrupted; no break is left behind"
done
killed() { begin; kill -KILL "$started"; wait "$started" 2>/dev/null; sed -n 1p add; }
check "killed hard: the break is still there" "$(killed; [ "$(files)" = "$before" ] || echo different)" 'echo $(($1 - $2))
different'
check "killed hard: --restore" "$(judge --restore; grep -c '^PUT BACK' "$tmp/result") $(gone "$(cat "$tmp/main")")" "0   add
1 gone"
mkdir "$tmp/slow"; for tool in cut tr; do printf '#!/bin/sh\nsleep 0.5; exec %s "$@"\n' "$(command -v $tool)" > "$tmp/slow/$tool"; chmod +x "$tmp/slow/$tool"; done
(PATH=$tmp/slow:$PATH; killed) > /dev/null # as soon as the command runs, even if noting its number takes long
check "killed hard: at once" "$(judge --restore; grep -c '^PUT BACK' "$tmp/result") $(gone "$(cat "$tmp/main")")" "0   add
1 gone"
killed > /dev/null; one_line crlf 2 two TWO
check "killed hard: the next check" "$(with sh -c 'grep -q "1 - " add || grep -q two crlf')" "0 NOTICED"
one_line add 1 'echo $(($1 + $2))' 'echo $(($1 - $2))'
killed > /dev/null; echo 'edited later' >> add
check "killed hard: a later edit is kept" "$(judge --restore) $(tail -1 "$(sed -n 's/^  KEPT \(.*\): add as it was found.*/\1/p' "$tmp/result")")" "0   add edited later"
check "nothing to restore" "$(judge --restore)" "0 nothing to put back"
rm -f "$tmp/first"
"$SH" "$here/break-check.sh" --patch "$tmp/patch" -- sh -c 'echo $$ > "$1/first"; sleep 1; grep -q "1 - " add' sh "$tmp" > "$tmp/first-result" 2>&1 & started=$!
wait_for "$tmp/first"
check "a second check waits for the first" "$(with grep -q "1 - " add) $(wait "$started"; echo $?)" "1 NOT NOTICED 1"
: > .git/break-check.lock; check "an empty lock is no owner" "$(judge --restore)" "0 nothing to put back"
together() { # four checks that start at once: each finds the break in place and nobody else at work
  local i pids=''
  for i in 1 2 3 4; do
    brk --patch "$tmp/patch" -- sh -c 'mkdir "$1/in" || echo CLASH; grep -q "1 - " add || echo CLASH; sleep 0.1; rmdir "$1/in"' sh "$tmp" > "$tmp/at-once-$i" 2>&1 & pids="$pids $!"
  done
  for i in $pids; do wait "$i"; printf '%s ' $?; done
  echo "$(cat "$tmp"/at-once-* | grep -c CLASH) $([ "$(files)" = "$before" ] && echo same)$(ls -d .git/break-check .git/break-check.* 2> /dev/null)"
}
check "together: one after another" "$(together; together; together)" "$(for i in 1 2 3; do echo "1 1 1 1 0 same"; done)"
killed > /dev/null
check "together: after one that was killed hard" "$(together)" "1 1 1 1 0 same"
set +m

# What is refused, with nothing changed and nothing run
not() { rm -f "$tmp/ran"; echo "$(with touch "$tmp/ran" | cut -d ' ' -f 1 | tr -d ,)$([ ! -e "$tmp/ran" ] || echo ' ran') $(files | cmp -s - <(printf '%s\n' "$before") && echo same) $(cat ../outside)"; }
nothing="2 same outside"
one_line ../outside 1 outside inside; check "refused: outside" "$(not)" "$nothing"
one_line src/../../outside 1 outside inside; check "refused: outside, by a detour" "$(not)" "$nothing"
printf -- '--- /dev/null\n+++ b/../made\n@@ -0,0 +1 @@\n+x\n' > "$tmp/patch"; check "refused: a new file outside" "$(not)$([ ! -e ../made ] || echo ' made')" "$nothing"
one_line .git/config 1 '[core]' '[x]'; check "refused: the git folder" "$(not)" "$nothing"
one_line 'way/my file' 1 'a b' x; check "refused: behind a link" "$(not)" "$nothing"
printf 'diff --git a/link b/link\nindex 1..2 120000\n--- a/link\n+++ b/link\n@@ -1 +1 @@\n-add\n\\ No newline at end of file\n+new\n\\ No newline at end of file\n' > "$tmp/patch"
check "refused: a link" "$(not) $(readlink link)" "$nothing add"
one_line add 1 'echo nothing like it' x; check "refused: doesn't fit" "$(not)" "$nothing"
one_line add 2 '# staged' '# staged'; check "refused: changes nothing" "$(not)" "$nothing"
printf -- '--- a/add\n+++ b/add\n@@ -2 +2 @@\n-# staged\n+x\n--- a/crlf\n+++ b/crlf\n@@ -1 +1 @@\n-nope\n+x\n' > "$tmp/patch"; check "refused: one of two files doesn't fit" "$(not)" "$nothing"
: > "$tmp/patch"; check "refused: an empty patch" "$(not)" "$nothing"
one_line add 1 'echo $(($1 + $2))' x
check "refused: wrong calls" "$(code brk) $(code brk --patch "$tmp/patch") $(code brk --patch "$tmp/none" -- true) $(code brk -- true) $(code brk --timeout 0 --patch "$tmp/patch" -- true) $(code brk --timeout 1m --patch "$tmp/patch" -- true) $(code brk --restore -- true) $(code brk --what)" "2 2 2 2 2 2 2 2"
check "refused: no git checkout" "$(code brk --dir "$tmp" --patch "$tmp/patch" -- true)" 2

# Other places
cp "$tmp/patch" src/p; before=$(files); cd src || exit 1
check "break: --dir and a relative patch" "$(brk --dir deep --patch p -- sh -c 'pwd; cat ../../add' | grep -cE '/brk/src/deep$|^x$')" 2
cd .. && check "break: --dir leaves nothing" "$([ "$(files)" = "$before" ] && echo same)" same
git worktree add -q ../tree 2>/dev/null; cd ../tree || exit 1; before=$(files)
check "break: in a worktree" "$(judge --patch "$tmp/patch" -- grep -q '1 + ' add)" "0 NOTICED"

# Two tools that must not go by an old state: one builds again only when the source is newer, as make does,
# and Python takes its bytecode when time and size of the source are the same.
unset BREAK_CHECK_PAUSE PYTHONDONTWRITEBYTECODE PYTHONPYCACHEPREFIX
cd ../brk || exit 1; mkdir built; echo good > source
printf 'def add(a, b):\n    return a + b\n' > calc.py
cat > look <<'EOF'
if [ ! -e built/x ] || [ -n "$(find source -newer built/x)" ]; then cp source built/x; fi
echo "built $(cat built/x)"
command -v python3 > /dev/null || exit 0
python3 -c 'import sys; sys.path.insert(0, "."); import calc; print("sum", calc.add(2, 3))'
EOF
saw() { grep -E '^(built|sum) ' | flat; }
sees() { echo "built $1$(! command -v python3 > /dev/null || echo ";sum $2")"; }
one_line source 1 good evil; both=$(cat "$tmp/patch"); one_line calc.py 2 '    return a + b' '    return a - b'
printf '%s\n' "$both" >> "$tmp/patch"
check "stale: before any break" "$(sh ./look | saw)" "$(sees good 5)"
check "stale: the break is seen" "$(brk --patch "$tmp/patch" -- sh ./look | saw)" "$(sees evil -1)"
check "stale: the files put back are seen" "$(sh ./look | saw)" "$(sees good 5)"
rm -f "$tmp/main"; "$SH" "$here/break-check.sh" --patch "$tmp/patch" -- sh -c 'sh ./look > "$1/seen"; echo $$ > "$1/main"; sleep 60' sh "$tmp" > /dev/null 2>&1 & started=$!
wait_for "$tmp/main"; kill -KILL "$started"; wait "$started" 2>/dev/null; brk --restore > /dev/null
check "stale: put back after a hard kill" "$(saw < "$tmp/seen") $(sh ./look | saw)" "$(sees evil -1) $(sees good 5)"

# ---- repeat-run.sh
cd "$tmp" || exit 1; mkdir rep
rep() { "$SH" "$here/repeat-run.sh" "$@"; }
judge() { local rc=0; rep "$@" > "$tmp/result" 2>&1 || rc=$?; echo "$rc $(tail -1 "$tmp/result")"; } # exit code and last line
told() { grep -c "$1" "$tmp/result"; }
check "repeat: once" "$(judge -- true) $(told '^exit 0: 1 of 1, middle time [0-9.]* s ')" "0 FAILED 0 of 1 runs 1"
check "repeat: counts each exit code" "$(judge --times 12 -- sh -c 'case $((REPEAT_RUN % 4)) in 0) exit 1 ;; 1) exit 7 ;; esac') $(told '^exit 0: 6 of 12,') $(told '^exit 1: 3 of 12,') $(told '^exit 7: 3 of 12,')" "1 FAILED 6 of 12 runs 1 1 1"
check "repeat: shows the first run of each kind" "$(judge --times 9 --parallel 3 -- sh -c 'echo "number $REPEAT_RUN"; [ "$REPEAT_RUN" -lt 7 ] || { echo late >&2; exit 1; }') $(grep -A 2 '^OUTPUT' "$tmp/result" | flat)" "1 FAILED 3 of 9 runs OUTPUT of run 1, exit 0, the end of it:;number 1;OUTPUT of run 7, exit 1, the end of it:;number 7;late"
check "repeat: only the end of the output" "$(judge -- sh -c 'i=0; while [ $i -lt 200 ]; do i=$((i + 1)); echo "line $i"; done; printf end') $(told '^line') $(told '^end$')" "0 FAILED 0 of 1 runs 39 1"
check "repeat: --dir and no input" "$(echo x | judge --dir rep -- sh -c 'pwd; [ -z "$(cat)" ]') $(told '/rep$')" "0 FAILED 0 of 1 runs 1"
check "repeat: one after another" "$(judge --times 5 -- sh -c 'mkdir rep/one && sleep 0.1 && rmdir rep/one')" "0 FAILED 0 of 5 runs"
check "repeat: side by side" "$(judge --times 3 --parallel 3 -- sh -c 'touch rep/here-$REPEAT_RUN; n=0; until [ -e rep/here-1 ] && [ -e rep/here-2 ] && [ -e rep/here-3 ]; do sleep 0.1; n=$((n + 1)); [ $n -lt 50 ] || exit 1; done')" "0 FAILED 0 of 3 runs"
check "repeat: the middle time" "$(judge --times 3 -- sh -c 'sleep $((REPEAT_RUN / 2))') $(told '^exit 0: 3 of 3, middle time 1\.[0-9]* s (0\.[0-9]* to 1\.[0-9]*)$')" "0 FAILED 0 of 3 runs 1"
check "repeat: a run that crashes" "$(judge -- sh -c 'kill -KILL $$') $(told '^exit 137: 1 of 1')" "1 FAILED 1 of 1 runs 1"
check "repeat: a run that hangs" "$(judge --times 3 --each 1 -- sh -c '[ "$REPEAT_RUN" -ne 2 ] || { trap "" TERM; echo $$ > hung; while :; do sleep 1; done; }') $(told '^stopped after 1 s: 1 of 3') $(gone "$(cat hung)")" "1 FAILED 1 of 3 runs 1 gone"
check "repeat: the time is over" "$(judge --times 3 --timeout 1 -- sh -c '[ "$REPEAT_RUN" -lt 2 ] || { echo $$ > hung; sleep 60; }') $(gone "$(cat hung)")" "3 FAILED 0 of 1 runs (2 of 3 not finished in 1 seconds) gone"
check "repeat: the time is over after a failure" "$(judge --times 3 --timeout 1 -- sh -c '[ "$REPEAT_RUN" -ge 2 ] || exit 1; sleep 60')" "1 FAILED 1 of 1 runs (2 of 3 not finished in 1 seconds)"
check "repeat: a process left behind is stopped" "$(judge -- sh -c 'sleep 60 & echo $! > child') $(gone "$(cat child)")" "0 FAILED 0 of 1 runs gone"
check "repeat: an unknown command" "$(judge --times 3 -- no-such-command | cut -d : -f 1)" "2 NOT RUN"
check "repeat: wrong calls" "$(code rep) $(code rep --) $(code rep --times 0 -- true) $(code rep --times x -- true) $(code rep --each 1s -- true) $(code rep --dir nope -- true) $(code rep --what -- true)" "2 2 2 2 2 2 2"
set -m
rm -f hung; "$SH" "$here/repeat-run.sh" --times 4 --parallel 2 -- sh -c 'echo $$ >> hung; sleep 60' > result 2>&1 & started=$!
wait_for hung; sleep 0.3; kill -TERM "$started"; rc=0; wait "$started" 2>/dev/null || rc=$?
check "repeat: interrupted" "$rc $(while read -r one; do gone "$one"; done < hung | flat)" "143 gone;gone"
set +m
check "repeat: leaves no folder" "$(find "$tmp" -maxdepth 1 -name 'repeat.*')" ""
cd brk || exit 1; before=$(files); one_line add 1 'echo $(($1 + $2))' 'echo $(($1 - $2))'
check "repeat: with a break in place" "$(BREAK_CHECK_PAUSE=0 brk --patch "$tmp/patch" -- "$SH" "$here/repeat-run.sh" --times 3 -- sh -c 'sh ./add 5 3 | grep -x 8' | grep -c '^FAILED 3 of 3 runs$') $([ "$(files)" = "$before" ] && echo same)" "1 same"

# ---- hold-turn.sh
hold() { "$SH" "$here/hold-turn.sh" "$@"; }
check "hold: waits and says what to do" "$(SECONDS=0; hold 1 | cut -c 1-11; [ "$SECONDS" -ge 1 ] && echo waited)" "Waited 1 s.
waited"
check "hold: wrong calls" "$(code hold 0) $(code hold x) $(code hold 61) $(code hold 1 1)" "2 2 2 2"

# ---- one-commit.sh
one() { "$SH" "$here/one-commit.sh" "$@"; }
last() { one "$@" > "$tmp/one" 2>&1 < "$tmp/message" || true; tail -n 1 "$tmp/one"; }
said() { sed -n "s/^$1=//p" "$tmp/one"; }
put() { echo "$2" > "$1" && git add -- "$1" && git commit -qm "$3"; } # file, content, message
shop() { # a clone with a remote, and a branch `feat` with two commits
  rm -rf "$tmp/one-remote" "$tmp/one repo" "$tmp/one-other"
  git init -q --bare "$tmp/one-remote" && git clone -q "$tmp/one-remote" "$tmp/one repo" 2>/dev/null && cd "$tmp/one repo" || exit 1
  printf '1\n2\n3\n4\n5\n6\n7\n8\n9\n' > list; git add list; git commit -qm 'base'; git push -q origin main; git remote set-head origin main
  git switch -qc feat; put a one 'add a'; put b two 'add b'
}
others() { git clone -q "$tmp/one-remote" "$tmp/one-other" && cd "$tmp/one-other" && git switch -q "$1" && put "$2" "$3" "$4" && git push -q origin "$1"; cd "$tmp/one repo" || exit 1; } # branch, file, content, message
printf 'Add a and b\n\nBecause.\n' > "$tmp/message"

shop
check "one: a level branch" "$(last check .) $(said behind) $(said ahead) $(said pushed)" "READY 0 2 never"
check "one: nothing to rebase" "$(last rebase .)" "NOTHING (the branch is level with origin/main)"
check "one: squash" "$(last squash .) $(said backup)" "SQUASHED backup/feat"
check "one: proof" "$(last prove .) $(said commits) $(said tree)" "PROVED 1 clean"
check "one: a first push needs no force" "$(said push | sed 's/.* push/push/')" "push --set-upstream origin feat"
check "one: the message" "$(git log -1 --format=%B | flat)" "Add a and b;;Because.;"
check "one: the backup holds the commits" "$(git log --format=%s backup/feat | flat)" "add b;add a;base"
check "one: out of order" "$(code one squash . < "$tmp/message") $(code one continue .) $(code one abort .)" "2 2 2"

git push -q -u origin feat; pushed=$(git rev-parse HEAD); put c three 'add c'
check "one: a second round" "$(last check .) $(last squash .) $(said backup) $(last prove .)" "READY SQUASHED backup/feat-2 PROVED"
check "one: the push is pinned to what was seen" "$(said push | sed 's/.* push/push/')" "push --force-with-lease=refs/heads/feat:$pushed origin feat"
others feat z other 'from elsewhere'
check "one: the pinned push is refused after another push" "$(eval "$(said push)" 2>&1 | grep -c 'stale info')" 1
check "one: unseen commits on the remote" "$(last check .) $(said unseen | sed 's/^[^ ]* //')" "STOPPED (origin/feat has commits that were never in this checkout) test: from elsewhere"

shop; last check . > /dev/null; last squash . > /dev/null; back=$(said back); last prove . > /dev/null
check "one: the printed push works in a folder with a space" "$(eval "$(said push)" > /dev/null 2>&1; git ls-remote origin feat | cut -f 1)" "$(git rev-parse HEAD)"
check "one: the printed way back too" "$(eval "$back" > /dev/null; git rev-parse HEAD)" "$(git rev-parse backup/feat)"
shop; git switch -q -c "it's"; last check . > /dev/null; last squash . > /dev/null; last prove . > /dev/null
check "one: and with a quote in the branch" "$(eval "$(said push)" > /dev/null 2>&1; git ls-remote origin "it's" | cut -f 1)" "$(git rev-parse HEAD)"

shop; git push -q -u origin feat; others main m new 'move main'; local=$(git rev-parse main)
check "one: behind" "$(last check .) $(said behind)" "READY 1"
check "one: behind, squash alone" "$(last squash .)" "STOPPED (the branch is 1 commits behind origin/main: rebase first, or use --stay-behind)"
check "one: rebase" "$(last rebase .) $(said ahead) $(said compared)" "REBASED 2 same content as a merge of both sides"
check "one: rebase, squash, proof" "$(last squash .) $(last prove .) $(said behind) $(cat m a b | flat)" "SQUASHED PROVED 0 new;one;two"
check "one: the local base stays" "$(git rev-parse main)" "$local"
check "one: rebased since the last push" "$(last check .)" "READY"
shop; others main m new 'move main'
check "one: stays behind if wanted" "$(last check .) $(last squash . --stay-behind) $(last prove .) $(said note)" "READY SQUASHED PROVED the branch stays 1 commits behind origin/main"

shop; sed 's/5/five/' list > l && mv l list && git commit -qam 'five'; others main list '1' 'cut the list'; start=$(git rev-parse HEAD)
check "one: conflict" "$(last check .) $(last rebase .) $(said conflict) $(said commit | sed 's/^[^ ]* //')" "READY CONFLICT list five"
check "one: another start meanwhile" "$(last check .)" "STOPPED (another git operation is under way: rebase-merge)"
check "one: go on with an open conflict" "$(last continue .) $(said conflict)" "CONFLICT list"
check "one: markers left in the file" "$(last continue . list)" "STOPPED (conflict markers are still in list)"
check "one: abort" "$(last abort .) $(git rev-parse HEAD) $(git status --porcelain)" "ABORTED $start "
check "one: resolved" "$(last rebase .) $(printf '1\nfive\n' > list; last continue . list) $(last squash .) $(last prove .) $(flat < list)" "CONFLICT REBASED SQUASHED PROVED 1;five"

shop; echo x >> a; check "one: a changed file" "$(last check .)" "STOPPED (uncommitted or new files: 1)"
git checkout -q -- a; echo x > new; check "one: a new file" "$(last check .)" "STOPPED (uncommitted or new files: 1)"; rm new
git switch -q main; check "one: the base itself" "$(last check .)" "STOPPED (main is the base itself)"
git switch -q --detach feat; check "one: on no branch" "$(last check .)" "STOPPED (HEAD is on no branch)"
git switch -qc empty main; check "one: nothing on the branch" "$(last check .)" "NOTHING (empty has no commit that origin/main lacks)"
git switch -q feat; GIT_AUTHOR_NAME=Ann GIT_AUTHOR_EMAIL=ann@example.com put d four 'add d'
check "one: commits by others" "$(last check .) $(said author)" "STOPPED (the branch holds commits by others) Ann <ann@example.com>"
check "one: commits by others, allowed" "$(last check . --others-ok)" READY
mv ../one-remote ../one-away; check "one: the remote can't be read" "$(last check .)" "STOPPED (origin can't be read)"; mv ../one-away ../one-remote
check "one: another base" "$(git push -q origin main:release; last check . --base release --others-ok) $(said base)" "READY origin/release"
check "one: no such base" "$(last check . --base nope --others-ok)" "STOPPED (origin has no branch nope, or it can't be read)"
last check . --others-ok > /dev/null; put e five 'add e'; check "one: moved between the steps" "$(last squash .)" "STOPPED (the branch has moved since the last step)"

shop; mkdir -p .git/hooks; printf '#!/bin/sh\necho no >&2; exit 1\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit; tip=$(git rev-parse HEAD)
check "one: a hook refuses" "$(last check .) $(last squash . | sed 's/;.*//') $(git rev-parse HEAD) $(git status --porcelain) $(git branch --list 'backup/*')" "READY STOPPED (git refused the commit, most likely a hook $tip  "
printf '#!/bin/sh\necho hooked >> a; git add a\n' > .git/hooks/pre-commit
check "one: a hook changes files" "$(last squash .) $(last prove . | sed 's/from .*/from/')" "SQUASHED NOT PROVED (the content differs from"

shop; mkdir -p .git/hooks; tip=$(git rev-parse HEAD); last check . > /dev/null
printf '#!/bin/sh\ntouch "%s/hook-began"; sleep 1\n' "$tmp" > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
"$SH" "$here/one-commit.sh" squash . < "$tmp/message" > /dev/null 2>&1 & squash=$!
until [ -e "$tmp/hook-began" ] || ! kill -0 $squash 2>/dev/null; do sleep 0.1; done
kill -TERM $squash; wait $squash 2>/dev/null
check "one: interrupted" "$? $(git rev-parse HEAD) $(git status --porcelain)$(git branch --list 'backup/*')" "130 $tip "

shop; others main m new 'move main'; git fetch -q; git merge -q --no-ff --no-commit origin/main > /dev/null 2>&1; echo by hand > extra; git add extra; git commit -qm 'merge with a change of its own'; others2() { cd ../one-other && put n newer 'move again' && git push -q origin main; cd "../one repo" || exit 1; }; others2
check "one: a merge with changes of its own" "$(last check .) $(said merges) $(last rebase . | sed 's/;.*//')" "READY 1 STOPPED (the rebase lost changes that a merge inside the branch had made"
check "one: no step takes the result after that" "$(code one squash . < "$tmp/message") $(code one prove .)" "2 2"
own_merge() { # a branch whose merge of the base has a change of its own, then a commit on `list`
  shop; others main m new 'move main'; git fetch -q
  git merge -q --no-ff --no-commit origin/main > /dev/null 2>&1; [ -z "$1" ] || { echo by hand > "$1"; git add "$1"; }; git commit -qm 'merge the base'
  merge=$(git rev-parse --short HEAD); sed 's/5/five/' list > l && mv l list && git commit -qam 'five'; start=$(git rev-parse --short HEAD)
}
base_moves() { cd ../one-other && put "$1" "$2" 'move again' && git push -q origin main; cd "../one repo" || exit 1; }
own_merge extra; base_moves list 1
check "one: a conflict, and a merge with changes of its own" "$(last check .) $(last rebase .) $(printf '1\nfive\n' > list; last continue . list) $(said differs)" "READY CONFLICT STOPPED (a rebase leaves merges out, and these held changes of their own: $merge; to go back: git reset --hard $start) extra"
check "one: no step takes that result" "$(code one squash . < "$tmp/message") $(code one prove .)" "2 2"
own_merge ''; base_moves list 1
check "one: a conflict, and a plain merge of the base" "$(last check .) $(last rebase .) $(printf '1\nfive\n' > list; last continue . list) $(last squash .) $(last prove .)" "READY CONFLICT REBASED SQUASHED PROVED"
# A git that has no "merge-tree --write-tree"
printf '#!/bin/sh\ncase " $* " in *" merge-tree "*) exit 129 ;; esac\nexec "%s" "$@"\n' "$(command -v git)" > "$tmp/bin/git"; chmod +x "$tmp/bin/git"
own_merge extra; base_moves n newer
check "one: an older git names the merges" "$(PATH=$tmp/bin:$PATH; last check .) $(PATH=$tmp/bin:$PATH; last rebase .)" "READY STOPPED (a rebase leaves merges out, and git can't tell here whether these held changes of their own: $merge; to go back: git reset --hard $start)"
shop; others main m new 'move main'
check "one: an older git, no merges" "$(PATH=$tmp/bin:$PATH; last check .) $(PATH=$tmp/bin:$PATH; last rebase .)" "READY REBASED"
rm "$tmp/bin/git"
shop; others main m new 'move main'; git fetch -q; git merge -q --no-edit origin/main; put c three 'add c'
check "one: a merge of the base, level" "$(last check .) $(said behind) $(said merges) $(last squash .) $(last prove .)" "READY 0 1 SQUASHED PROVED"

shop; printf '\0\1\2' > bin; git mv list 'my list'; printf 'run\n' > tool; chmod +x tool; ln -s a link; git add -A; git commit -qm 'kinds of files'
check "one: modes, a rename, a link, binary" "$(last check .) $(last squash .) $(last prove .) $(git diff --name-status -M main | cut -f1 | flat)" "READY SQUASHED PROVED A;A;A;A;R100;A"

git remote remove origin
check "one: no remote" "$(last check .) $(said base) $(said remote)" "READY main none"
check "one: one commit already" "$(said ahead) $(last prove .) $(said push)" "1 PROVED "
git worktree add -q ../one-tree -b side main; cd ../one-tree || exit 1; put s side 'side'
check "one: in a worktree" "$(last check .) $(last squash .) $(last prove .)" "READY SQUASHED PROVED"
check "one: wrong calls" "$(code one) $(code one check) $(code one what .) $(code one check "$tmp") $(code one check . --what) $(code one squash . none < "$tmp/message") $(code one squash . < /dev/null)" "2 2 2 2 2 2 2"
cd "../one repo" && git switch -q main && put list changed 'change the list' && git switch -qc gone feat~1 2>/dev/null; git rm -q 'my list' 2>/dev/null || git rm -q list; git commit -qm 'delete the list'
check "one: a file deleted here and changed there" "$(last check . --base main) $(last rebase .) $(rm -f list; last continue . list) $(last prove .)" "READY CONFLICT REBASED PROVED"

# ---- retro.sh
retro() { "$SH" "$here/retro.sh" "$@"; }
loops=$HOME/.local/state/sergios-tech/loops; mkdir -p "$loops"; cd "$tmp" || exit 1
"$here/../tests/fixtures/make-run-folder.sh" "$tmp/planted" > /dev/null; "$here/../tests/fixtures/make-run-folder.sh" --clean "$tmp/spotless" > /dev/null
ledger=$(cd planted/ledger && pwd) past=$loops/ledger-exports; mv planted/ledger-exports "$past"
facts=$(retro facts "$past"); lines() { printf '%s\n' "$facts" | grep -E "$1"; }
check "facts: total" "$(lines '^TOTAL')" "TOTAL 4 units, 1 parked, 0 with errors, 7 review rounds, 4 of them repeats, 7 findings, 4 failed stages, 0 decisions"
check "facts: units" "$(lines '^UNIT' | cut -d '|' -f 1-6 | flat)" "UNIT A | SHIPPED | 7 Done | 2 rounds | 0 fix lists | 15 min ;UNIT B | SHIPPED | 7 Done | 2 rounds | 0 fix lists | 17 min ;UNIT C | SHIPPED | 7 Done | 3 rounds | 1 fix lists | 21 min ;UNIT D | PARKED | 1 Implement | 0 rounds | 0 fix lists | 0 min "
check "facts: a finding" "$(lines '^FINDING 6 ')" 'FINDING 6 | C review-1 | medium CONFIRMED | introduced | docs/reports.md:6 | `monthly` is missing from the list of reports | fixed'
check "facts: a parked question" "$(lines '^PARKED' | grep -c '^PARKED D | 1 Implement | question | Text: The unit .* | Options: EUR; .* | Recommendation: none.* | Answer:$')" 1
check "facts: time" "$(lines '^(TIME|STAGE 3)' | flat)" "TIME 2026-03-02T09:02:00Z to 2026-03-02T09:44:00Z, 42 min;STAGE 3 Review | 7 runs | 4 failed | 24 min | longest 4 min in C"
check "facts: the commits before and after a review" "$(lines '^HEADS B' | cut -d '|' -f 3,4)" " 1 Implement $(git -C "$ledger" rev-parse --short=7 B-import-a-bank-statement~1) | 3 Review $(git -C "$ledger" rev-parse --short=7 B-import-a-bank-statement)"
check "facts: files" "$(lines '^FILES [.C]' | flat)" "FILES . | .loop-state.md, UNITS.md, launch-sheet.md;FILES C | STATE.md, review-1.md, review-2.md, review-3.md;FILES C/fix-1 | .tasks-state.md, TASKS.md"
check "facts: a clean run" "$(retro facts spotless/ledger-exports | tail -1 | sed 's/.*: //')" "nothing went wrong"

# A run with everything that the other one lacks
odd=$loops/odd; mkdir -p "$odd/X/fix-1" "$odd/wt/X-ledger" "$odd/.git-like"
odd_run() { # last Q2, approved, stage and status of X -> its state file
  printf 'Source: gh:o/r 1\nApproved at: %s\n\n```text\nQ2: Revise: more\nQ2: %s\n```\n\n| Unit | Lane | Stage | Status | Round | Retries | Last error | Updated |\n|---|---|---|---|---|---|---|---|\n| X | l | %s | %s | 5 | ERROR 2/2, poll timeout 0/2, base-moved 0/1 | exit 1: a | b \\| c | 2024-03-01T00:30:00Z |\n| Y | l | 0 Prepare | SKIPPED | 0 | ERROR 0/2 | none | 2024-02-29T00:00:00Z |\n\n## Decisions\n| # | Question | Options | Chosen | Why |\n|---|---|---|---|---|\n| 1 | Which lane? | l; m | l | recommended: closest |\n' "$2" "$1" "$3" "$4" > "$odd/.loop-state.md"
}
state_is() { odd_run "$@"; retro facts "$odd" | sed -n '1s/.*| //p'; }
check "state: finished" "$(state_is Approve 2024-02-28T23:30:00Z '5 Full checks' ERROR)" finished
check "state: going" "$(state_is Approve 2024-02-28T23:30:00Z '1 Implement' RUNNING)" "going: X RUNNING"
check "state: waits for an answer" "$(state_is Approve 2024-02-28T23:30:00Z '1 Implement waits: answer' PARKED)" "going: X PARKED (waits: answer)"
check "state: never approved" "$(state_is 'Revise: x' pending '-' READY)" "not started"
check "state: cancelled" "$(state_is Cancel pending '-' READY)" cancelled
check "facts: a run that never ran is not called clean" "$(retro facts "$odd" | grep -c 'nothing went wrong')" 0
odd_run Approve 2024-02-28T23:30:00Z '5 Full checks' ERROR
cat > "$odd/X/STATE.md" <<'EOF'
# X: Odd

Stage: 5 Full checks
Head: bbbbbbb0000000000000000000000000000000000

## Evidence
- 0 Prepare | PASS | worktree added | Head aaaaaaa | 2024-02-28T23:50:00Z
- 2 Gates | FAIL | make a | tee log: exit 1 | Head bbbbbbb | 2024-02-29T00:10:00Z
- 2 Gates | PASS | make a: exit 0 | Head bbbbbbb | 2024-02-29T00:12:00Z
- 2 Gates | PASS | carried: make a: exit 0; clean rebase onto ccccccc | Head bbbbbbb | 2024-02-29T00:12:00Z
- 4 Verify | PASS | VERIFY PASS (NOTE no usage section) | Head bbbbbbb | 2024-03-01T00:12:00Z

## Decisions
| # | Question | Options | Chosen | Why |
|---|---|---|---|---|
| 1 | Port? | 80; 81 | 81 | recommended: 80 needs root |

## Follow-ups
- Name the port in the README
EOF
printf 'Report\n\nIt breaks.\n\nREVIEW FINDINGS (1 confirmed, 0 plausible, 0 fixed)\n' > "$odd/X/review-1.md"
printf '| # | Verdict | severity | origin | file:line | problem and trigger | suggested fix | status |\n|---|---|---|---|---|---|---|---|\n| 1 | PLAUSIBLE | low | introduced | `a.c:3` | `x | y` is \\| wrong | swap | open |\n\nREVIEW FINDINGS (0 confirmed, 1 plausible, 0 fixed)\n' > "$odd/X/review-rebase-1.md"
printf '| # | Task | Status |\n|---|---|---|\n| 1 | T | ERROR |\n\n## Log\n\n- 1 ERROR: tests fail\n' > "$odd/X/fix-1/.tasks-state.md"
echo note > "$odd/notes.md"; echo no > "$odd/wt/X-ledger/x"
facts=$(retro facts "$odd")
check "facts: an error with bars in it" "$(lines '^UNIT X')" "UNIT X | ERROR | 5 Full checks | 5 rounds | 1 fix lists | 1462 min | ERROR 2/2: exit 1: a | b | c | "
check "facts: a leap day" "$(lines '^TIME')" "TIME 2024-02-28T23:30:00Z to 2024-03-01T00:30:00Z, 1500 min"
check "facts: failed, unsteady, noted" "$(lines '^(FAILED|UNSTEADY|NOTE )' | flat)" "FAILED X | 2 Gates | make a | tee log: exit 1 | bbbbbbb | 20 min;UNSTEADY X | 2 Gates | failed, then passed on bbbbbbb;NOTE X | 4 Verify | NOTE no usage section)"
check "facts: a carried line is no run" "$(lines '^STAGE 2')" "STAGE 2 Gates | 2 runs | 1 failed | 22 min | longest 20 min in X"
check "facts: decisions and follow-ups" "$(lines '^(DECISION|LATER)' | flat)" "DECISION X | Port? | 81 | recommended: 80 needs root;LATER X | Name the port in the README;DECISION run | Which lane? | l | recommended: closest"
check "facts: a failed task" "$(lines '^TASK')" "TASK X/fix-1 | 1 ERROR: tests fail"
check "facts: a report without a table" "$(lines '^UNREAD' | sed 's/.*X/X/')" "X/review-1.md | REVIEW FINDINGS (1 confirmed, 0 plausible, 0 fixed)"
check "facts: a finding with bars in it" "$(lines '^FINDING')" 'FINDING 1 | X review-rebase-1 | low PLAUSIBLE | introduced | a.c:3 | `x | y` is | wrong | open'
check "facts: files, but no worktree" "$(lines '^FILES' | flat)" "FILES . | .loop-state.md, notes.md;FILES X | STATE.md, review-1.md, review-rebase-1.md;FILES X/fix-1 | .tasks-state.md"
check "facts: not a run" "$(code retro facts "$tmp")" 2

# Which runs are of this repository
cp -R "$past" "$loops/ledger-later"; sed 's/T09:44/T10:44/; s/| PARKED |/| RUNNING |/' "$past/.loop-state.md" > "$loops/ledger-later/.loop-state.md"
check "runs: the latest first, no other project's" "$(retro runs "$ledger/docs")" "RUN $loops/ledger-later | going: D RUNNING | 4 units | 2026-03-02T10:44:00Z
RUN $past | finished | 4 units | 2026-03-02T09:44:00Z"
check "runs: none" "$(cd "$tmp/repo" && retro runs)" ""
check "runs: not a checkout" "$(code retro runs "$tmp")" 2

# Copies
before=$(git -C "$ledger" status --porcelain; git -C "$ledger" for-each-ref)
echo local >> "$ledger/README.md"; mkdir "$ledger/node_modules"; echo node_modules/ >> "$ledger/.gitignore"; echo tool > "$ledger/node_modules/tool"
copy=$(retro copy "$past" "$ledger")
check "copy: where" "$copy" "$past/retro/copy-1"
check "copy: with uncommitted edits and installed tools" "$(tail -1 "$copy/README.md") $(cat "$copy/node_modules/tool")" "local tool"
check "copy: a clean repository" "$(git -C "$copy" status --porcelain)$(git -C "$copy" ls-files | grep -c node_modules)" 0
check "copy: of a commit" "$(cd "$(retro copy "$past" "$ledger" C-monthly-report~1)" && pwd && grep -c 'read_text()' ledger/reports/monthly.py)" "$past/retro/copy-2
1"
check "copy: no such commit" "$(code retro copy "$past" "$ledger" nope)" 2
check "try: in the copy, with the exit code" "$(retro try "$copy" sh -c 'pwd; exit 3' | sed 's/, .*//' | flat) $(code retro try "$copy" sh -c 'exit 3')" "$copy;EXIT 3 3"
check "try: only in a copy" "$(code retro try "$ledger" true)" 2
check "patch: nothing edited" "$(code retro patch "$copy" 1)" 2
printf 'import unittest\n\nfrom tools import check_docs\n\n\nclass DocsTest(unittest.TestCase):\n    def test_listed(self):\n        self.assertEqual(check_docs.missing(), [])\n' > "$copy/tests/test_docs.py"
mkdir "$copy/__pycache__"; echo x > "$copy/__pycache__/x"; printf 'Notes\n' >> "$copy/docs/reports.md"
check "patch: fits" "$(retro patch "$copy" 1 | tail -1)" "FITS $ledger: $past/retro/1.patch"
check "patch: only the edits" "$(git apply --numstat "$past/retro/1.patch" | cut -f 3 | flat)" "docs/reports.md;tests/test_docs.py"
echo other >> "$ledger/docs/reports.md"
check "patch: no longer fits" "$(retro patch "$copy" 1 2> /dev/null | tail -1) $(code retro patch "$copy" 1)" "DOES NOT FIT $ledger: $past/retro/1.patch 1"
git -C "$ledger" checkout -q docs/reports.md
check "prove: an old commit, its repair, and what does not fit" "$(retro prove "$past" "$ledger" "$past/retro/1.patch" A-export-entries-as-csv~1 main -- sh -c 'ls tests/test_docs.py; ! python3 tools/check_docs.py || echo listed; test -z "$(find . -name "*.rej")"' | sed 's/, [0-9]* s$//' | flat)" \
  "COMMIT A-export-entries-as-csv~1;DOES NOT FIT: patch failed: docs/reports.md:5;tests/test_docs.py;docs/reports.md does not list csv_export;EXIT 0;COMMIT main;tests/test_docs.py;listed;EXIT 0"
check "prove: no commit, no command, no patch" "$(code retro prove "$past" "$ledger" "$past/retro/1.patch" -- true x) $(code retro prove "$past" "$ledger" "$past/retro/1.patch" main main --) $(code retro prove "$past" "$ledger" nope main -- true)" "2 2 2"
mkdir "$past/retro/copy-9"; echo mine > "$past/retro/copy-9/file"
check "clean: only the copies" "$(retro clean "$past" | flat) $(cd "$past/retro" && echo *)" "REMOVED $past/retro/copy-1;REMOVED $past/retro/copy-2 1.patch copy-9"
check "clean: the installed tools are still there" "$(cat "$ledger/node_modules/tool")" tool
git -C "$ledger" checkout -q README.md .gitignore; rm -r "$ledger/node_modules"
check "copies: the project is as before" "$(git -C "$ledger" status --porcelain; git -C "$ledger" for-each-ref)" "$before"
check "retro: unknown command" "$(code retro nope)" 2

# ---- prototype.sh
proto() { "$SH" "$here/prototype.sh" "$@"; }
mkdir "$tmp/My Booth" "$tmp/hooks"; cd "$tmp/My Booth" || exit 1; git init -q
check "prototype: no commit yet" "$(code proto new . x)" 3
mkdir sub && echo one > page && printf 'node_modules/\n' > .gitignore && git add -A && git commit -qm one
for hook in pre-commit post-checkout post-commit; do printf '#!/bin/sh\ntouch "%s/hook-ran"\nexit 1\n' "$tmp" > "$tmp/hooks/$hook"; done
chmod +x "$tmp"/hooks/*; git config core.hooksPath "$tmp/hooks"; git config commit.gpgSign true
echo two >> page; echo staged > new; git add new; echo mine > 'my note'
state() { git status --porcelain; git diff HEAD; git log --oneline main; git stash list; }
before=$(state); out=$(proto new sub 'Pay late?'); tree=$HOME/.local/state/sergios-tech/prototypes/my-booth/pay-late
check "prototype: where it is" "$(echo "$out" | grep -E '^(tree|branch|base)=' | flat)" "tree=$tree;branch=prototype/pay-late;base=$(git rev-parse --short main)"
check "prototype: names what it lacks" "$(echo "$out" | grep '^not in it: ' | flat)" 'not in it: new;not in it: page;not in it: "my note"'
check "prototype: starts from the last commit" "$(cat "$tree/page") $(git -C "$tree" status --porcelain)" "one "
git branch prototype/taken; mkdir -p "${tree%/*}/taken-2"
check "prototype: a name in use" "$(proto new . taken | sed -n 's/^branch=//p') $(git rev-parse prototype/taken)" "prototype/taken-3 $(git rev-parse main)"
check "prototype: list" "$(proto list . | flat)" "prototype/pay-late $tree;prototype/taken-3 ${tree%/*}/taken-3"
check "prototype: runs in its folder, with no input" "$(proto run "$tree" -- sh -c 'cat; pwd; echo "$1"; exit 7' sh 'a  b' | flat) $(code proto run "$tree" -- sh -c 'exit 7')" "$tree;a  b 7"
check "prototype: runs no git" "$(code proto run "$tree" -- git push) $(code proto start "$tree" 9 -- /usr/bin/git daemon)" "3 3"
echo x > "$tree/p.py"; mkdir "$tree/node_modules"; echo big > "$tree/node_modules/m"; echo shot > "$tree/.prototype/a.png"
check "prototype: not removed with uncommitted work" "$(code proto remove "$tree") $(cat "$tree/p.py")" "3 x"
check "prototype: commit" "$(proto commit "$tree" 'Try it' | cut -d ' ' -f 1,3-) $(git show --name-only --format=%s prototype/pay-late | flat)" "committed on prototype/pay-late Try it;;p.py"
check "prototype: nothing to commit" "$(proto commit "$tree" again)" "nothing to commit"
if command -v python3 > /dev/null; then
  port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("", 0)); print(s.getsockname()[1])')
  serve='import os, sys, threading, http.server as h
threading.Thread(target=lambda: sys.stdin.read() or os._exit(0), daemon=True).start()
h.HTTPServer(("127.0.0.1", int(os.environ["PORT"])), h.SimpleHTTPRequestHandler).serve_forever()'
  get() { python3 -c 'import sys, urllib.request as u; print(u.urlopen("http://127.0.0.1:%s/%s" % tuple(sys.argv[1:])).read().decode(), end="")' "$port" "$1" 2>/dev/null || echo none; }
  check "prototype: a server that ends with its input" "$(code proto start "$tree" "$port" -- sh -c 'python3 -c "$1"; true' sh "$serve") $(get p.py)" "0 x"
  check "prototype: a second start replaces the first" "$(code proto start "$tree" "$port" -- python3 -c "$serve") $(get p.py)" "0 x"
  check "prototype: the port is taken" "$(code proto start "${tree%/*}/taken-3" "$port" -- true) $(get p.py)" "3 x"
  check "prototype: stop" "$(proto stop "$tree") $(get p.py) $(proto stop "$tree")" "stopped none nothing was running"
  check "prototype: a server that fails" "$(proto start "$tree" "$port" -- sh -c 'echo no such module; exit 1' 2>&1 | flat)" "no such module;prototype: the server has ended; its last lines are above"
  code proto start "$tree" "$port" -- python3 -c "$serve" > /dev/null
  echo "$(cut -d ' ' -f 1 "$tree/.prototype/pid") 1" > "$tree/.prototype/pid.new"; cp "$tree/.prototype/pid" "$tree/.prototype/pid.old"; mv "$tree/.prototype/pid.new" "$tree/.prototype/pid"
  check "prototype: another process with that number is left alone" "$(proto stop "$tree") $(get p.py)" "nothing was running x"
  mv "$tree/.prototype/pid.old" "$tree/.prototype/pid"
fi
check "prototype: remove" "$(proto remove "$tree" | grep -c "prototype/pay-late $(git rev-parse --short prototype/pay-late)") $([ ! -e "$tree" ] && echo gone) $(git branch --list 'prototype/*' | tr -d ' +' | flat)" "1 gone prototype/taken;prototype/taken-3"
[ -z "${port-}" ] || check "prototype: remove stops the server" "$(get p.py)" none
eval "$(proto new . by Hand | sed -n 's/^undo=//p')" > /dev/null 2>&1
check "prototype: the printed commands remove it" "$([ ! -e "${tree%/*}/by-hand" ] && echo gone) $(git branch --list 'prototype/by*')" "gone "
check "prototype: the checkout is as before, no hook ran" "$([ "$(state)" = "$before" ] && echo same) $([ ! -e "$tmp/hook-ran" ] || echo ran)" "same "

# It works in the worktree of a prototype and nowhere else
other=${tree%/*}/taken-3; git worktree add -q --detach "$tmp/elsewhere" 2>/dev/null; ln -s "$PWD" "${tree%/*}/link"
for place in . "$tmp/elsewhere" "${tree%/*}/taken-2" "${tree%/*}/link" "$other/.prototype"; do
  check "prototype: refused in ${place##*/}" "$(code proto commit "$place" x) $(code proto run "$place" -- true) $(code proto start "$place" 9 -- true) $(code proto stop "$place") $(code proto remove "$place")" "3 3 3 3 3"
done
git -C "$other" -c core.hooksPath=/dev/null checkout -q -b feature
check "prototype: refused on another branch" "$(code proto commit "$other" x) $(code proto remove "$other") $(git branch --list feature | tr -d ' +')" "3 3 feature"
git worktree add -q -b prototype/mine "$tmp/my tree" main 2>/dev/null; echo work > "$tmp/my tree/work"
in_new_home() { HOME=$tmp/new-home code proto "$@"; }
check "prototype: refused when there are none yet" "$(in_new_home commit "$tmp/my tree" x) $(in_new_home run "$tmp/my tree" -- true) $(in_new_home remove "$tmp/my tree") $(cat "$tmp/my tree/work") $(git log -1 --format=%s prototype/mine)" "3 3 3 work one"
mkdir -p "$HOME/.cache/ms-playwright/chromium-1/chrome-linux" "$HOME/.cache/ms-playwright/firefox-2/firefox"
for file in chromium-1/chrome-linux/chrome chromium-1/chrome-linux/icon firefox-2/firefox/firefox; do echo > "$HOME/.cache/ms-playwright/$file"; done
chmod +x "$HOME"/.cache/ms-playwright/*/*/[cf]*; chmod -x "$HOME"/.cache/ms-playwright/*/*/icon
check "prototype: browsers" "$(proto browsers | sed -n "s|^$HOME/.cache/ms-playwright/||p" | flat)" "chromium-1/chrome-linux/chrome;firefox-2/firefox/firefox"
check "prototype: wrong calls" "$(code proto) $(code proto new .) $(code proto new . '?') $(code proto run "$other") $(code proto start "$other" x -- true) $(code proto commit "$other" '') $(code proto remove "$tmp/nope") $(code proto browsers x) $(code proto new "$tmp" x)" "2 2 2 2 2 2 2 2 3"
check "prototype: nothing was touched" "$([ "$(state)" = "$before" ] && echo same) $(git rev-parse feature)" "same $(git rev-parse main)"

echo "$passed passed, $failed failed ($tmp)$(command -v jq >/dev/null || echo '; the filters of issue-read.sh were not tested: no jq')"
[ "$failed" -eq 0 ]
