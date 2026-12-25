#!/usr/bin/env bash
# Keep the turn open for a moment while subagents work in the background.
#
#   hold-turn.sh [SECONDS]     1 to 60, by default 20
#
# Some sessions start every subagent in the background, whatever the call says. Their answers arrive
# between two tool calls, but only as long as the turn lasts, and a skill's permissions end with the turn.
# So the skill calls this again and again until it has every answer.
set -euo pipefail

seconds=${1:-20}
case $seconds in '' | *[!0-9]* | 0*) echo "usage: hold-turn.sh [SECONDS], 1 to 60" >&2; exit 2 ;; esac
[ "$#" -le 1 ] && [ "$seconds" -le 60 ] || { echo "usage: hold-turn.sh [SECONDS], 1 to 60" >&2; exit 2; }
sleep "$seconds"
echo "Waited $seconds s. If an answer is still missing, call this again instead of ending the turn."
