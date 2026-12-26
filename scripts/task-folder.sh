#!/usr/bin/env bash
# Creates the folder for a new task list, spec, plan, report or ticket and prints its absolute path.
#   task-folder.sh <name>           ~/.local/state/sergios-tech/tasks/<project>/<date>-<name>
#   task-folder.sh --dir <folder>   that folder
#
# A folder that already holds a TASKS.md or a .tasks-state.md may be in use. Then the first free one of
# <folder>-2, <folder>-3 and so on is taken. The same goes for one that holds a SPEC.md, a PLAN.md, an
# ARCHITECTURE.md or a TICKET.md, except with --dir, so that a task list can be put beside its source.
# Exit 0: the folder is ready. 2: it could not be made.
set -u

usage() { echo "usage: task-folder.sh <name> | --dir <folder>" >&2; exit 2; }
slug() { printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//'; }

spec=SPEC.md
case "${1-}" in
  --dir) [ $# -eq 2 ] && [ -n "$2" ] || usage; folder=${2%/} spec= ;;
  -* | '') usage ;;
  *)
    [ $# -eq 1 ] || usage
    name=$(slug "$1")
    [ -n "$name" ] || usage
    top=$(git rev-parse --show-toplevel 2>/dev/null) || top=$PWD
    project=$(slug "${top##*/}")
    folder=${HOME:?}/.local/state/sergios-tech/tasks/${project:-project}/$(date +%Y-%m-%d)-$name
    ;;
esac

free=$folder n=1
while [ -e "$free/TASKS.md" ] || [ -e "$free/.tasks-state.md" ] ||
  { [ -n "$spec" ] && { [ -e "$free/$spec" ] || [ -e "$free/PLAN.md" ] || [ -e "$free/ARCHITECTURE.md" ] || [ -e "$free/TICKET.md" ]; }; }; do
  n=$((n + 1))
  free=$folder-$n
done
mkdir -p -- "$free" && cd -- "$free" && pwd || exit 2
