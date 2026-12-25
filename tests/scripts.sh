#!/usr/bin/env bash
# Tests the plugin's scripts in throwaway repositories.
#   tests/scripts.sh                    run them with bash
#   SH=/path/to/bash tests/scripts.sh   run them with another one, such as the bash 3.2 of macOS
# The repositories stay in the temporary folder that the last line names.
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
# shellcheck disable=SC2016
one='- [ ] 1. [small] First\n  - Verify: `true`\n  - Covers: AC-1\n'
# shellcheck disable=SC2016
two='- [ ] 2. Second\n  - Done when: it works\n  - Depends: 1\n  - Covers: AC-1, `R-1`\n'
table='\n## Coverage\n\n| Demand | What | Tasks |\n|---|---|:---|\n| AC-1 | a \\| b | 1, 2 |\n| R-1 | c | 2 |\n'
check "list: good" "$(list "# T\n\n## Tasks\n\n$one\n$two$table")" "0 "
check "list: summary" "$(tail -1 "$tmp/result")" "2 tasks (2 open), 0 blocked, 2 demands (0 without a task yet), 0 problems"
check "list: no table" "$(list '- [ ] 1. A\n  Verify: x\n- [x] 2. Done long ago\n')" "0 "
check "list: CRLF" "$(list '- [ ] 1. A\r\n  - Verify: x\r\n  - Depends: none\r\n')" "0 "
# shellcheck disable=SC2016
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
check "folder: --dir, relative" "$(folder --dir lists/a)" "$tmp/My Shop/sub/lists/a"
check "folder: outside a repository" "$(cd "$tmp/my run" && folder x)" "$tmp/user/.local/state/sergios-tech/tasks/my-run/$(date +%Y-%m-%d)-x"
check "folder: no name" "$(code folder)" 2
check "folder: name without letters" "$(code folder '../..')" 2
check "folder: unknown option" "$(code folder --help)" 2
check "folder: --dir with two folders" "$(code folder --dir "$tmp/one" "$tmp/two")" 2
check "folder: --dir without a folder" "$(code folder --dir '')" 2
touch "$tmp/file"
check "folder: can't be made" "$(code folder --dir "$tmp/file/x")" 2

echo "$passed passed, $failed failed ($tmp)"
[ "$failed" -eq 0 ]
