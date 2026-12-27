#!/usr/bin/env bash
# Capture the change under test as one patch, without touching the checkout.
#
#   freeze-change.sh [--dir CHECKOUT] [--base REF | --commit SHA] [--out OUTDIR] [-- PATH...]
#   freeze-change.sh [--dir CHECKOUT] --fingerprint
#
# Default change: the branch's commits since the default branch, plus uncommitted
# and untracked files. --base compares with another ref. --commit takes one commit.
# PATHs are relative to the repository root.
#
# OUTDIR gets change.patch, files.txt (status and path) and scope.txt (key=value).
# Without --out, a new temporary folder is made. scope.txt and the first 60 lines of
# files.txt are printed: out= is the folder, lines= counts added and removed lines.
# --fingerprint prints one line that changes whenever HEAD or a file changes.
# Exit: 0 captured, 2 bad arguments or git error, 3 the change is empty.
set -euo pipefail

die() { echo "freeze-change: $*" >&2; exit 2; }
need() { [ "$#" -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }

dir=. base='' commit='' out='' only_print=''
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dir) need "$@"; dir=$2; shift 2 ;;
    --base) need "$@"; base=$2; shift 2 ;;
    --commit) need "$@"; commit=$2; shift 2 ;;
    --out) need "$@"; out=$2; shift 2 ;;
    --fingerprint) only_print=1; shift ;;
    --) shift; break ;;
    *) die "unknown argument: $1" ;;
  esac
done
[ -z "$base" ] || [ -z "$commit" ] || die "use --base or --commit, not both"

root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $dir"
if [ -z "$only_print" ]; then
  if [ -n "$out" ]; then mkdir -p -- "$out"; else out=$(mktemp -d "${TMPDIR:-/tmp}/change.XXXXXX"); fi
  out=$(cd -- "$out" && pwd)
fi
cd -- "$root"

resolve() { git rev-parse --verify --quiet --end-of-options "$1^{commit}"; }

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# The working tree as a git tree, built in a private index so the user's stays as it is.
# The copy keeps its time: by that, git knows which files it has to read again.
index=$(git rev-parse --git-path index)
[ ! -f "$index" ] || cp -p -- "$index" "$tmp/index"
GIT_INDEX_FILE=$tmp/index git add -A -- . 2>"$tmp/err" || die "cannot read the working tree: $(cat "$tmp/err")"
work=$(GIT_INDEX_FILE=$tmp/index git write-tree)
head=$(resolve HEAD || echo none)
fingerprint="$head $work"
if [ -n "$only_print" ]; then echo "$fingerprint"; exit 0; fi

empty=$(git hash-object -t tree /dev/null)
base_ref=''
if [ -n "$commit" ]; then
  to=$(resolve "$commit") || die "no such commit: $commit"
  from=$(resolve "$to^") || from=$empty
  base_ref="parent of $commit"
else
  to=$work
  if [ -n "$base" ]; then
    resolve "$base" >/dev/null || die "no such ref: $base"
    base_ref=$base
  else
    for ref in origin/HEAD origin/main origin/master origin/dev main master dev; do
      if resolve "$ref" >/dev/null; then base_ref=$ref; break; fi
    done
  fi
  if [ "$head" = none ]; then
    from=$empty base_ref="no commits yet"
  elif [ -n "$base_ref" ]; then
    from=$(git merge-base "$base_ref" HEAD) || die "no common commit with $base_ref; pass --base"
  else
    from=$head base_ref="HEAD (no default branch found)"
  fi
fi

opts=(--no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ -M)
git diff "${opts[@]}" "$from" "$to" -- "$@" > "$out/change.patch"
git diff "${opts[@]}" --name-status "$from" "$to" -- "$@" > "$out/files.txt"
lines=$(git diff "${opts[@]}" --numstat "$from" "$to" -- "$@" | awk '{ n += $1 + $2 } END { print n + 0 }')
{
  echo "out=$out"
  echo "root=$root"
  echo "base_ref=$base_ref"
  echo "from=$from"
  echo "to=$to"
  echo "fingerprint=$fingerprint"
  echo "files=$(wc -l < "$out/files.txt" | tr -d ' ')"
  echo "lines=$lines"
} > "$out/scope.txt"
cat "$out/scope.txt"
head -n 60 "$out/files.txt"
[ -s "$out/files.txt" ] || exit 3
