#!/usr/bin/env bash
# Read a repository with git, and nothing else. Safe to approve in advance: plain git
# is not, since even `git grep -O` runs a program and `git diff --output` writes a file.
#
#   git-read.sh CHECKOUT diff|show|log|grep|status [ARG...]
#   git-read.sh CHECKOUT copy COMMIT-OR-TREE     unpack it into a new folder, print the path
set -euo pipefail

die() { echo "git-read: $*" >&2; exit 2; }
[ "$#" -ge 2 ] || die "usage: git-read.sh CHECKOUT diff|show|log|grep|status|copy [ARG...]"
dir=$1 action=$2; shift 2
[ -d "$dir" ] || die "no such folder: $dir"

# No pager, no monitor program from the repository's settings, no write to the index.
export GIT_OPTIONAL_LOCKS=0
run() { git --no-pager -C "$dir" -c core.fsmonitor=false "$@"; }

if [ "$action" = copy ]; then
  [ "$#" -eq 1 ] || die "copy takes one commit or tree"
  tree=$(run rev-parse --verify --quiet --end-of-options "$1^{tree}") || die "no such commit or tree: $1"
  copy=$(mktemp -d "${TMPDIR:-/tmp}/change.XXXXXX")
  export GIT_INDEX_FILE=$copy.index
  trap 'rm -f -- "$copy.index"' EXIT
  run read-tree "$tree"
  run checkout-index --all --prefix="$copy/"
  echo "$copy"
  exit 0
fi

# Every argument is checked, also after `--`, which may just be the value of `-e`.
for arg in "$@"; do
  case "$arg" in
    --oneline | --only-matching | --or) ;;
    --o* | --ext* | --textc*) die "option not allowed: $arg" ;;
    --*) ;;
    -*O*) die "option not allowed: $arg (give a pattern its own argument: -e PATTERN)" ;;
  esac
done
case "$action" in
  diff | show | log) run "$action" --no-color --no-ext-diff --no-textconv "$@" ;;
  grep | status) run "$action" "$@" ;;
  *) die "not a reading command: $action" ;;
esac
