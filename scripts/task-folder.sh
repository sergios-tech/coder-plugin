#!/usr/bin/env bash
# Creates the folder for a new task list, spec, plan, report or ticket and prints its absolute path.
#   task-folder.sh <name> [<checkout>]   ~/.local/state/sergios-tech/tasks/<project>/<date>-<name>
#   task-folder.sh --dir <folder>        that folder
#
# The project is the one of <checkout>, else of the current folder. A folder that already holds something may
# be in use. Then the first free one of <folder>-2, <folder>-3 and so on is taken. With --dir only a TASKS.md
# or a .tasks-state.md counts, so that a task list can be put beside its source.
# Exit 0: the folder is ready. 2: it could not be made.
set -u

usage() { echo "usage: task-folder.sh <name> [<checkout>] | --dir <folder>" >&2; exit 2; }
slug() { printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//'; }

list=''
case "${1-}" in
  --dir) [ $# -eq 2 ] && [ -n "$2" ] || usage; folder=${2%/} list=yes ;;
  -* | '') usage ;;
  *)
    [ $# -le 2 ] || usage
    name=$(slug "$1")
    [ -n "$name" ] || usage
    at=$(cd -- "${2:-$PWD}" && pwd) || exit 2
    top=$(git -C "$at" rev-parse --show-toplevel 2>/dev/null) || top=$at
    project=$(slug "${top##*/}")
    folder=${HOME:?}/.local/state/sergios-tech/tasks/${project:-project}/$(date +%Y-%m-%d)-$name
    ;;
esac

used() {
  if [ -n "$list" ]; then [ -e "$1/TASKS.md" ] || [ -e "$1/.tasks-state.md" ]
  else [ -n "$(ls -A -- "$1" 2>/dev/null)" ]; fi
}
free=$folder n=1
while used "$free"; do
  n=$((n + 1))
  free=$folder-$n
done
mkdir -p -- "$free" && cd -- "$free" && pwd || exit 2
