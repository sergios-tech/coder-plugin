#!/usr/bin/env bash
# Keeps a throwaway prototype apart: a branch prototype/<slug> in a worktree of its own (TREE), outside
# the checkout. What changes something works only there, and nothing here pushes.
#
#   prototype.sh new CHECKOUT WORD...        make the branch, from the last commit, and its TREE
#   prototype.sh list CHECKOUT               the prototypes of this repository, as "BRANCH TREE"
#   prototype.sh run TREE -- COMMAND...      run it, but not git, in TREE without a keyboard; exits as it does
#   prototype.sh start TREE PORT -- COMMAND...   run a server in the background and wait until PORT answers
#   prototype.sh stop TREE                   stop that server with all its children
#   prototype.sh commit TREE MESSAGE         commit everything in TREE that git does not ignore
#   prototype.sh remove TREE                 stop the server, then remove the worktree and the branch
#   prototype.sh browsers                    paths of the browsers on this machine, for a driver
#
# TREE is ~/.local/state/sergios-tech/prototypes/<project>/<slug>. When the branch or the folder exists, both
# get the first free number, as in <slug>-2. `new` prints tree=, branch=, base= and undo=, the commands that
# remove both by hand, and a line "not in it:" for each file whose uncommitted changes the prototype lacks.
# TREE/.prototype/ is ignored by git and goes with the worktree: the server's log, pictures, a browser driver.
#
# The project's git hooks do not run: a prototype need not pass its checks, and a hook could do more.
# Exit 0: done. 1: git or the server failed. 2: wrong call. 3: refused; the message says why.
set -u

die() { local code=$1; shift; echo "prototype: $*" >&2; exit "$code"; }
usage() { sed -n '5,12s/^# *//p' "$0" >&2; exit 2; }
slug() { printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//'; }
quiet() { git -c core.hooksPath=/dev/null -c core.fsmonitor=false -c commit.gpgSign=false "$@"; }
all=${HOME:?}/.local/state/sergios-tech/prototypes

place() { # TREE -> tree, branch and run, if it is the worktree of a prototype
  local home
  tree=$(cd -- "$1" 2>/dev/null && pwd) || die 2 "no such folder: $1"
  # Without the folder there is no prototype. An empty name here would let any path through.
  home=$(cd -- "$all" 2>/dev/null && pwd -P) || die 3 "not made by this script: $1"
  case $(cd -- "$tree" && pwd -P) in "$home"/*/*) ;; *) die 3 "not made by this script: $1" ;; esac
  [ "$(git -C "$tree" rev-parse --show-toplevel 2>/dev/null)" -ef "$tree" ] || die 3 "not the top of a worktree: $1"
  branch=$(git -C "$tree" symbolic-ref --quiet --short HEAD)
  case $branch in prototype/*) ;; *) die 3 "$1 is on ${branch:-no branch}, not on a prototype's branch" ;; esac
  run=$tree/.prototype
}
start_of() { # changes when the number is given to another process; nothing for one that has ended
  if [ -r "/proc/$1/stat" ]; then sed -n '/) [ZX] /!s/.*) //p' "/proc/$1/stat" 2>/dev/null | cut -d ' ' -f 20
  else ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' '_'; fi
}
no_git() { case ${1##*/} in git) die 3 "git is not run this way: read with git-read.sh, commit with 'commit'" ;; esac; }
answers() { (exec 3<> "/dev/tcp/localhost/$1") 2>/dev/null; }
halt() { # stops the server that `start` began, with its process group
  local pid began now n=0
  [ -f "$run/pid" ] || return 1
  read -r pid began < "$run/pid"; rm -f "$run/pid"
  # The first process may be gone while its children run. Its number is not given away before they end.
  now=$(start_of "$pid")
  [ -z "$now" ] || [ "$now" = "$began" ] || return 1
  kill -- "-$pid" 2>/dev/null || return 1
  while kill -0 -- "-$pid" 2>/dev/null; do
    [ "$n" -lt 10 ] || { kill -KILL -- "-$pid" 2>/dev/null; break; }
    n=$((n + 1)); sleep 1
  done
}

command=${1-}; [ $# -gt 0 ] && shift
case $command in
new)
  [ $# -ge 2 ] && name=$(slug "${*:2}") && [ -n "$name" ] || usage
  root=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || die 3 "not a git checkout: $1"
  base=$(git -C "$root" rev-parse --verify --quiet --short HEAD) || die 3 "the project has no commit yet: $root"
  project=$(slug "${root##*/}") free=$name n=1
  project=$all/${project:-project}
  while git -C "$root" show-ref --verify --quiet "refs/heads/prototype/$free" || [ -e "$project/$free" ]; do
    n=$((n + 1)); free=$name-$n
  done
  tree=$project/$free
  mkdir -p -- "$project" || exit 1
  out=$(quiet -C "$root" worktree add --no-track -b "prototype/$free" "$tree" HEAD 2>&1) || die 1 "$out"
  mkdir -p "$tree/.prototype" && echo '*' > "$tree/.prototype/.gitignore" || exit 1
  echo "tree=$tree"
  echo "branch=prototype/$free"
  echo "base=$base"
  printf 'undo=git -C %q worktree remove %q && git -C %q branch -D prototype/%s\n' "$root" "$tree" "$root" "$free"
  quiet -C "$root" status --porcelain --untracked-files=all | sed 's/^...//; s/^/not in it: /' | head -n 40
  ;;

list)
  [ $# -eq 1 ] || usage
  git -C "$1" worktree list --porcelain 2>/dev/null |
    awk '/^worktree /{ sub(/^worktree /, ""); tree = $0 } /^branch refs\/heads\/prototype\//{ print substr($2, 12), tree }'
  ;;

run)
  [ $# -ge 3 ] && [ "$2" = -- ] || usage
  place "$1"; shift 2
  no_git "$1"
  cd -- "$tree" && exec "$@" < /dev/null
  ;;

start)
  [ $# -ge 4 ] && [ "$3" = -- ] || usage
  case $2 in '' | *[!0-9]*) usage ;; esac
  place "$1"; port=$2; shift 3
  no_git "$1"
  halt
  ! answers "$port" || die 3 "something else answers on port $port; take another one"
  # Some servers end when their input does, so they get one that stays open and empty.
  rm -f "$run/in"; mkfifo "$run/in" || exit 1
  set -m # gives the server a process group of its own
  (trap '' HUP; cd -- "$tree" && export PORT="$port" && exec "$@") <> "$run/in" > "$run/log" 2>&1 &
  pid=$!
  set +m
  echo "$pid $(start_of "$pid")" > "$run/pid"
  n=0
  until answers "$port"; do
    if [ -z "$(start_of "$pid")" ]; then tail -n 20 "$run/log" >&2; halt; die 1 "the server has ended; its last lines are above"; fi
    [ "$n" -lt 90 ] || { tail -n 20 "$run/log" >&2; halt; die 1 "port $port does not answer after 90 seconds; the last lines are above"; }
    n=$((n + 1)); sleep 1
  done
  echo "running on port $port; log: $run/log"
  ;;

stop)
  [ $# -eq 1 ] || usage
  place "$1"
  if halt; then echo stopped; else echo "nothing was running"; fi
  ;;

commit)
  [ $# -eq 2 ] && [ -n "$2" ] || usage
  place "$1"
  quiet -C "$tree" add -A || exit 1
  if git -C "$tree" diff --cached --quiet; then echo "nothing to commit"; exit 0; fi
  quiet -C "$tree" commit -q -m "$2" || exit 1
  echo "committed $(git -C "$tree" rev-parse --short HEAD) on $branch"
  ;;

remove)
  [ $# -eq 1 ] || usage
  place "$1"
  [ -z "$(quiet -C "$tree" status --porcelain)" ] || die 3 "$tree has uncommitted changes; commit them first, so that they can be brought back"
  halt
  last=$(git -C "$tree" rev-parse --short HEAD)
  common=$(cd -- "$tree" && cd -- "$(git rev-parse --git-common-dir)" && pwd) || exit 1
  quiet --git-dir="$common" worktree remove --force "$tree" && quiet --git-dir="$common" branch -q -D "$branch" || exit 1
  rmdir "${tree%/*}" 2>/dev/null
  echo "removed $tree and $branch. Until git cleans up, 'git branch $branch $last' brings it back"
  ;;

browsers)
  [ $# -eq 0 ] || usage
  for name in google-chrome chromium chromium-browser microsoft-edge firefox; do command -v "$name"; done
  # The folders in which browser drivers keep their own, on Linux and macOS, and the applications of macOS.
  for folder in "$HOME"/.cache/ms-playwright "$HOME"/.cache/puppeteer "$HOME"/Library/Caches/ms-playwright /Applications; do
    [ ! -d "$folder" ] || find "$folder" -maxdepth 7 -type f -perm -100 \( -name chrome -o -name '*headless*shell' -o -name firefox \
      -o -name Chromium -o -name 'Google Chrome' -o -name 'Google Chrome for Testing' -o -name 'Microsoft Edge' \) 2>/dev/null
  done | sort
  ;;

*) usage ;;
esac
