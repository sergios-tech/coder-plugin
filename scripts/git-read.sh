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

# Outside a repository, git grep and git diff would read any folder.
root=$(run rev-parse --show-toplevel 2>/dev/null) || root=$(run rev-parse --absolute-git-dir) || die "not a git checkout: $dir"

if [ "$action" = copy ]; then
  [ "$#" -eq 1 ] || die "copy takes one commit or tree"
  tree=$(run rev-parse --verify --quiet --end-of-options "$1^{tree}") || die "no such commit or tree: $1"
  copy=$(mktemp -d "${TMPDIR:-/tmp}/change.XXXXXX")
  dir=$root # in a subfolder, git would unpack only that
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
    --o* | --ext* | --textc* | --no-i | --no-in | --no-ind | --no-inde | --no-index*) die "option not allowed: $arg" ;;
    --*) ;;
    -*O*) die "option not allowed: $arg (give a pattern its own argument: -e PATTERN)" ;;
  esac
done

# Given two paths of which one is outside the repository, git diff compares them as plain files.
inside() { # path; also true if there is no such file
  local at=$1
  case $at in /dev/null) return 0 ;; /*) ;; *) at=$base/$at ;; esac
  if [ ! -d "$at" ] || { [ -L "$at" ] && [ "$at" = "${at%/}" ]; }; then
    [ -e "$at" ] || [ -L "$at" ] || return 0
    at=${at%/*}/
  fi
  at=$(cd -P -- "$at" 2>/dev/null && pwd -P) || return 1
  until [ "$at" -ef "$root" ]; do
    [ "$at" != / ] || return 1
    at=${at%/*}; at=${at:-/}
  done
}
two_paths() {
  local path base
  while [ "$#" -gt 0 ]; do
    case $1 in --) shift; break ;; -*) shift ;; *) break ;; esac
  done
  [ "$#" -eq 2 ] || return 0
  base=$(CDPATH='' cd -- "$dir" && pwd -P)
  for path in "$@"; do inside "$path" || die "outside the repository: $path"; done
}
[ "$action" != diff ] || two_paths "$@"

case "$action" in
  diff | show | log) run "$action" --no-color --no-ext-diff --no-textconv "$@" ;;
  grep | status) run "$action" "$@" ;;
  *) die "not a reading command: $action" ;;
esac
