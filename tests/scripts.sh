#!/usr/bin/env bash
# Tests scripts/freeze-change.sh and scripts/git-read.sh in throwaway repositories.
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

echo "$passed passed, $failed failed ($tmp)"
[ "$failed" -eq 0 ]
