#!/usr/bin/env bash
# Run a command once or many times, and count how often it fails and how long it takes.
#
#   repeat-run.sh [--dir FOLDER] [--times N] [--parallel N] [--each SECONDS] [--timeout SECONDS] -- COMMAND [ARG...]
#
# The command runs in FOLDER (default: the current one), --times times (default 1), one run after another
# or --parallel at a time. A run that takes longer than --each is stopped and counts as failed. --timeout
# (default 100) is for the whole call: what has not ended by then is stopped and not counted.
#
# Each run gets no input, finds its number in REPEAT_RUN, for example as the seed for chance, and has a
# process group of its own. What it leaves running is stopped when it ends.
#
# Prints for each exit status how many runs had it, their middle, shortest and longest time, and the end of
# the output of the first of them. The last line counts the failures. Exit: 0 every run exited 0, 1 a run
# failed, 2 wrong call or the command can't be run, 3 the time was over before all runs were done, and
# none had failed.
set -u

die() { echo "repeat-run: $*" >&2; exit 2; }
need() { [ "$#" -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }
count() { need "$@"; case $2 in *[!0-9]* | 0*) die "$1 takes a whole number above 0, not $2" ;; esac; }

dir=. times=1 parallel=1 each='' limit=100
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dir) need "$@"; dir=$2; shift 2 ;;
    --times) count "$@"; times=$2; shift 2 ;;
    --parallel) count "$@"; parallel=$2; shift 2 ;;
    --each) count "$@"; each=$2; shift 2 ;;
    --timeout) count "$@"; limit=$2; shift 2 ;;
    --) shift; break ;;
    *) die "unknown argument: $1" ;;
  esac
done
[ "$#" -gt 0 ] || die "usage: repeat-run.sh [--dir FOLDER] [--times N] [--parallel N] [--each SECONDS] [--timeout SECONDS] -- COMMAND [ARG...]"
folder=$(cd -- "$dir" 2>/dev/null && pwd) || die "no such folder: $dir"
[ "$parallel" -le "$times" ] || parallel=$times
tmp=$(mktemp -d "${TMPDIR:-/tmp}/repeat.XXXXXX") || exit 2

group=() run=() began=() # for each place: the process group in it, the number of its run, when it started
stop() { # process groups: ask, then force
  local one n=0 left=1
  for one in "$@"; do kill -TERM -- "-$one" 2>/dev/null; done
  while [ -n "$left" ] && [ "$n" -lt 10 ]; do
    left=''
    for one in "$@"; do ! kill -0 -- "-$one" 2>/dev/null || left=1; done
    [ -z "$left" ] || sleep 0.1
    n=$((n + 1))
  done
  for one in "$@"; do kill -KILL -- "-$one" 2>/dev/null; done
  for one in "$@"; do wait "$one" 2>/dev/null; done
}
stop_all() {
  local place all=''
  for ((place = 0; place < parallel; place++)); do all="$all ${group[place]:-}"; done
  # shellcheck disable=SC2086
  stop $all
}
# shellcheck disable=SC2329
leave() { trap '' INT TERM HUP; stop_all; exit "$1"; }
trap 'rm -rf -- "$tmp"' EXIT
trap 'leave 130' INT
trap 'leave 143' TERM
trap 'leave 129' HUP

start() { # place, number of the run, command
  local place=$1 number=$2
  shift 2
  run[place]=$number began[place]=$SECONDS
  set -m
  (
    export REPEAT_RUN=$number
    TIMEFORMAT=%R
    # Without the inner braces, `time` would write to the output of the command.
    { time { (cd -- "$folder" && exec "$@") < /dev/null > "$tmp/$number.out" 2>&1; }; } 2> "$tmp/$number.time"
    echo "$?" > "$tmp/$number.part" && mv "$tmp/$number.part" "$tmp/$number.status"
  ) 2>/dev/null &
  group[place]=$!
  set +m
}
finish() { # place, exit status or a word: note the result and clear the place
  local time
  stop "${group[$1]}"
  # The shell may have written there too, such as that the command crashed. Some languages write 0,123.
  time=$(grep -E '^[0-9]+[.,][0-9]+$' "$tmp/${run[$1]}.time" 2>/dev/null | tail -n 1 | tr ',' '.')
  echo "$2 ${run[$1]} ${time:-$((SECONDS - ${began[$1]}))}" >> "$tmp/results"
  group[$1]=''
}

next=1 busy=1
: > "$tmp/results"
while [ -n "$busy" ]; do
  busy=''
  for ((place = 0; place < parallel; place++)); do
    if [ -n "${group[place]:-}" ]; then
      if [ -f "$tmp/${run[place]}.status" ]; then
        status=$(cat "$tmp/${run[place]}.status")
        finish "$place" "$status"
        case $status in 126 | 127)
          stop_all
          LC_ALL=C cut -b 1-300 "$tmp/${run[place]}.out" | tail -n 5
          echo "NOT RUN: a command was not found or can't be executed (exit $status)."
          exit 2 ;;
        esac
      elif ! kill -0 "${group[place]}" 2>/dev/null && [ ! -f "$tmp/${run[place]}.status" ]; then finish "$place" killed
      elif [ -n "$each" ] && [ $((SECONDS - began[place])) -gt "$each" ]; then finish "$place" stopped
      fi
    fi
    if [ -z "${group[place]:-}" ] && [ "$next" -le "$times" ]; then start "$place" "$next" "$@"; next=$((next + 1)); fi
    [ -z "${group[place]:-}" ] || busy=1
  done
  [ -z "$busy" ] || [ "$SECONDS" -le "$limit" ] || { stop_all; break; }
  [ -z "$busy" ] || sleep 0.05
done

name() { case $1 in stopped) echo "stopped after $each s" ;; killed) echo killed ;; *) echo "exit $1" ;; esac; }
for status in $(cut -d ' ' -f 1 "$tmp/results" | sort | uniq); do
  grep "^$status " "$tmp/results" | cut -d ' ' -f 3 | LC_ALL=C sort -n > "$tmp/times"
  n=$(wc -l < "$tmp/times" | tr -d ' ')
  echo "$(name "$status"): $n of $times, middle time $(sed -n "$(((n + 1) / 2))p" "$tmp/times") s ($(head -n 1 "$tmp/times") to $(tail -n 1 "$tmp/times"))"
done
for status in $(cut -d ' ' -f 1 "$tmp/results" | sort | uniq); do
  first=$(grep "^$status " "$tmp/results" | cut -d ' ' -f 2 | sort -n | head -n 1)
  echo "OUTPUT of run $first, $(name "$status"), the end of it:"
  tail -n 40 "$tmp/$first.out" | LC_ALL=C awk '{ print substr($0, 1, 300) }' # ends the last line too
done
done=$(wc -l < "$tmp/results" | tr -d ' ') failed=$(grep -vc '^0 ' "$tmp/results")
[ "$done" -eq "$times" ] || note=" ($((times - done)) of $times not finished in $limit seconds)"
echo "FAILED $failed of $done runs${note:-}"
[ "$failed" -eq 0 ] || exit 1
[ "$done" -eq "$times" ] || exit 3
exit 0
