#!/usr/bin/env bash
# The waits and locks of a loop run. Each call ends by itself and prints one result line.
#   loop-wait.sh ci UNIT OWNER/REPO PR [MINUTES]         poll the checks of a pull request on GitHub
#       CI-POLL UNIT terminal|canceled|skipped|no-checks|conflict|error|timeout, then the check rows
#       CI-POLL UNIT merged SHA|closed (the pull request is no longer open, whatever its checks say)
#   loop-wait.sh worker UNIT WORKER STAMP FOLDER [WORKTREE...]   watch a worker that may still run
#       WORKER-DONE UNIT WORKER STATUS   or   WORKER-STALE UNIT WORKER
#   loop-wait.sh job PID-FILE STATE-FILE                 wait up to 9 minutes for a background job
#       JOB ended   or   JOB running (exit 3: call again)
#   loop-wait.sh lock RUN NAME UNIT STATE-FILE [MINUTES] take a lock, waiting up to 9 minutes
#       LOCK taken, LOCK waiting (exit 3: call again)   or   LOCK timeout (exit 4)
#   loop-wait.sh unlock RUN NAME UNIT                    release it, if it is this unit's
#       A slash in NAME, as in a branch, becomes a "-".
#   loop-wait.sh sweep RUN [RUNNING-UNIT...]             remove the locks of all other units, the marks of
#       their waits, and lock folders that have had no owner for a minute
#   loop-wait.sh conductor RUN                           one session conducts a run at a time
#       CONDUCTOR taken|yours|taken-over   or   CONDUCTOR busy PID (exit 3)
#   loop-wait.sh release RUN                             this session gives that up, because the run has ended
#       CONDUCTOR released   or   CONDUCTOR not yours (another session has it, or none)
#   loop-wait.sh may RUN UNIT push|merge STATE-FILE      wait up to 9 minutes while RUN/control.md holds this step
#       MAY yes, MAY outside (somebody else merges)   or   MAY waiting (exit 3: call again)
#   loop-wait.sh merged UNIT OWNER/REPO PR [MINUTES] [CONTROL-FILE]   wait until somebody has merged a
#       pull request on GitHub
#       MERGE-POLL UNIT merged SHA|closed|conflict|error|timeout
#       MERGE-POLL UNIT run (only with a CONTROL-FILE: its "Merge:" is no longer "outside", or it is gone)
#   loop-wait.sh answered UNIT STATE-FILE [MINUTES]      wait until the user has answered a parked question
#       ANSWERED UNIT   or   ANSWER-TIMEOUT UNIT
#   loop-wait.sh driven RUN                              does a session drive this run now? Changes nothing
#       DRIVEN yes TIME   or   DRIVEN no TIME (the time is now, in UTC)
#   loop-wait.sh after RUN                               wait until another run has ended
#       AFTER finished (or cancelled at launch), AFTER not started (nobody approved it)
#       or   AFTER stopped: UNIT... (nobody drives it, and these units are open)
#   loop-wait.sh beat STATE-FILE                         rewrite its "Updated:" line: still alive
# Exit 2: wrong call.
set -u

die() { echo "loop-wait: $*" >&2; exit 2; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
seconds() { date +%s; }
pause() { sleep "${LOOP_WAIT_SECONDS:-$1}"; }
patience=${LOOP_WAIT_CALL_SECONDS:-540}

epoch() { # an ISO time in UTC -> seconds; GNU, then BSD, then busybox
  date -u -d "$1" +%s 2>/dev/null || date -j -u -f %Y-%m-%dT%H:%M:%SZ "$1" +%s 2>/dev/null ||
    date -u -D %Y-%m-%dT%H:%M:%SZ -d "$1" +%s 2>/dev/null
}
beat() {
  [ -f "$1" ] || return 0
  NOW=$(now) awk '/^Updated:/ && !done { print "Updated: " ENVIRON["NOW"]; done = 1; next } { print }' "$1" > "$1.new" && mv -f "$1.new" "$1"
}
value() { sed -n "s/^$2: *//p" "$1" 2>/dev/null | head -n 1; }

# ---- processes, by /proc where it exists
name_of() { if [ -r "/proc/$1/comm" ]; then cat "/proc/$1/comm"; else ps -o comm= -p "$1" 2>/dev/null; fi; }
parent_of() { if [ -r "/proc/$1/status" ]; then sed -n 's/^PPid:[[:space:]]*//p' "/proc/$1/status"; else ps -o ppid= -p "$1" 2>/dev/null | tr -d ' '; fi; }
start_of() { # changes when the number is given to another process; nothing for one that has ended
  if [ -r "/proc/$1/stat" ]; then sed -n '/) [ZX] /!s/.*) //p' "/proc/$1/stat" 2>/dev/null | cut -d ' ' -f 20; else ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' '_'; fi
}
session() { # the first ancestor that is no shell: the program that runs this session
  local pid=$PPID name
  while [ "${pid:-1}" -gt 1 ]; do
    name=$(name_of "$pid"); name=${name##*/}
    case ${name#-} in sh | bash | dash | zsh | ksh | fish | env | timeout) pid=$(parent_of "$pid") ;; *) break ;; esac
  done
  echo "${pid:-1}"
}

conductor_of() { sed -n 's/^pid=\([0-9]*\) .*/\1/p' "$1/locks/conductor/owner" 2>/dev/null; }
driven() { # does a living session hold the conductor lock of run $1?
  local pid start
  pid=$(conductor_of "$1")
  start=$(sed -n 's/^pid=[0-9]* start=\([^ ]*\) .*/\1/p' "$1/locks/conductor/owner" 2>/dev/null)
  [ -n "$pid" ] && [ -n "$start" ] && [ "$(start_of "$pid")" = "$start" ]
}
open_units() { # the units of run $1 that have not ended, from the table of its .loop-state.md
  awk -F '|' '/^## /{ exit }
    /^\| *Unit *\|/{ table = 1; for (i = 2; i < NF; i++) { gsub(/^ +| +$/, "", $i); at[$i] = i }; next }
    table && /^\|/ && !/^\|[-| ]*$/ {
    unit = $2; stage = $at["Stage"]; state = $at["Status"]; gsub(/ /, "", unit); gsub(/ /, "", state)
    if (stage ~ /waits:/ || state !~ /^(SHIPPED|MERGED|PARKED|ERROR|SKIPPED)$/) printf "%s%s", (n++ ? " " : ""), unit }' "$1/.loop-state.md"
}

cancelled() { sed -n 's/^Q2: *//p' "$1/.loop-state.md" | tail -n 1 | grep -q '^Cancel'; } # the last answer counts
approved() { case $(value "$1/.loop-state.md" 'Approved at') in [0-9]*) ;; *) return 1 ;; esac; }
pull_request() { # OWNER/REPO PR -> "STATE SHA MERGEABLE", or nothing when it can't be read
  gh pr view "$2" --repo "$1" --json state,mergeCommit,headRefOid,mergeable \
    -q '.state + " " + (.mergeCommit.oid // .headRefOid) + " " + .mergeable' 2>/dev/null
}

command=${1-}; [ $# -gt 0 ] && shift
case $command in
ci)
  [ $# -eq 3 ] || [ $# -eq 4 ] || die "usage: ci UNIT OWNER/REPO PR [MINUTES]"
  unit=$1 repo=$2 pr=$3 end=$(($(seconds) + ${4:-120} * 60)) none=0 errors=0 unread=0 tab=$(printf '\t')
  say() { echo "CI-POLL $unit $1"; [ -z "${2-}" ] || printf '%s\n' "$2"; exit 0; }
  # Each read comes a pause after the last, the first one too, so that it sees what a push has started.
  while [ "$(seconds)" -lt "$end" ]; do
    pause 120
    out=$(gh pr checks "$pr" --repo "$repo" 2>&1); states=$(printf '%s\n' "$out" | grep "$tab" | cut -f 2)
    count() { printf '%s\n' "$states" | grep -cxE "$1"; }
    rows=$(count '.+')
    if [ "$rows" -gt 0 ]; then
      errors=0
      [ "$(count pending)" -eq 0 ] || continue
      if [ "$(count 'fail|cancel')" -gt 0 ]; then result=red
      elif [ "$(count skipping)" -lt "$rows" ]; then result=terminal
      else result=skipped; fi
    elif printf '%s' "$out" | grep -q 'no checks reported'; then
      none=$((none + 1)); [ "$none" -ge 2 ] || continue
      result=no-checks
    else
      errors=$((errors + 1)); [ "$errors" -lt 3 ] || say error "$out"
      continue
    fi
    # The checks count only while the pull request is open. After that "mergeable" may never get an answer.
    read -r state sha mergeable <<< "$(pull_request "$repo" "$pr")"
    case $state in
    MERGED) say "merged $sha" ;;
    CLOSED) say closed ;;
    OPEN) unread=0 ;;
    *) unread=$((unread + 1)); [ "$unread" -lt 3 ] || say error "gh pr view can't read the pull request"; continue ;;
    esac
    if [ "$result" = red ]; then
      # "gh pr checks" prints "fail" for a canceled check too, so its real result is read again.
      only=$(gh pr view "$pr" --repo "$repo" --json statusCheckRollup -q '[.statusCheckRollup[] | .conclusion // .state // ""]
        | if any(. == "CANCELLED") and all(IN("CANCELLED", "SUCCESS", "SKIPPED", "NEUTRAL")) then "canceled" else "failed" end' 2>/dev/null)
      if [ "$only" = canceled ]; then say canceled "$out"; else say terminal "$out"; fi
    fi
    case $mergeable in
    CONFLICTING) say conflict ;;
    MERGEABLE) if [ "$result" = no-checks ]; then say no-checks; else say "$result" "$out"; fi ;;
    esac
  done
  say timeout
  ;;

worker)
  [ $# -ge 4 ] || die "usage: worker UNIT WORKER STAMP FOLDER [WORKTREE...]"
  unit=$1 worker=$2 stamp=$3 state=$4/STATE.md; shift 3
  born=$(epoch "$stamp"); [ -n "$born" ] || die "not a time: $stamp"
  while :; do
    if [ "$(value "$state" Dispatch)" = "$stamp" ]; then
      status=$(value "$state" Status)
      case $status in SHIPPED | CI-PENDING | MERGED | PARKED | ERROR) echo "WORKER-DONE $unit $worker $status"; exit 0 ;; esac
    elif [ "$(seconds)" -lt $((born + 15 * 60)) ]; then pause 60; continue
    fi
    # No file changed for an hour. A worker that waits beats, and no subagent it waits for takes that long.
    [ -n "$(find "$@" -mmin -60 2>/dev/null | head -n 1)" ] || { echo "WORKER-STALE $unit $worker"; exit 0; }
    pause 300
  done
  ;;

job)
  [ $# -eq 2 ] || die "usage: job PID-FILE STATE-FILE"
  pid=$(cat "$1" 2>/dev/null); [ -n "$pid" ] || die "no process number in $1"
  end=$(($(seconds) + patience))
  while kill -0 "$pid" 2>/dev/null; do
    beat "$2"
    [ "$(seconds)" -lt "$end" ] || { echo "JOB running"; exit 3; }
    pause 15
  done
  echo "JOB ended"
  ;;

lock)
  [ $# -eq 4 ] || [ $# -eq 5 ] || die "usage: lock RUN NAME UNIT STATE-FILE [MINUTES]"
  name=${2//\//-} unit=$3 state=$4 limit=${5:-60}
  lock=$1/locks/$name since=$1/$3/.waits-for-$name
  [ -d "$1" ] || die "no run folder $1"
  mkdir -p "$1/locks" "$1/$3"
  end=$(($(seconds) + patience))
  [ -f "$since" ] || seconds > "$since"
  until mkdir "$lock" 2>/dev/null; do
    owner=$(cat "$lock/owner" 2>/dev/null)
    [ "${owner%% *}" != "$unit" ] || break
    beat "$state"
    if [ "$(seconds)" -ge $(($(cat "$since") + limit * 60)) ]; then rm -f "$since"; echo "LOCK timeout: $name is held by $owner"; exit 4; fi
    [ "$(seconds)" -lt "$end" ] || { echo "LOCK waiting: $name is held by $owner. Start nothing that needs it, call this again"; exit 3; }
    pause 20
  done
  echo "$unit $(now)" > "$lock/owner"; rm -f "$since"
  echo "LOCK taken"
  ;;

unlock)
  [ $# -eq 3 ] || die "usage: unlock RUN NAME UNIT"
  lock=$1/locks/${2//\//-}
  owner=$(cat "$lock/owner" 2>/dev/null)
  [ "${owner%% *}" = "$3" ] || { echo "LOCK not yours: ${owner:-free}"; exit 0; }
  rm -f "$lock/owner" && rmdir "$lock" && echo "LOCK released"
  ;;

sweep)
  [ $# -ge 1 ] && [ -d "$1" ] || die "usage: sweep RUN [RUNNING-UNIT...]"
  run=$1; shift
  for lock in "$run"/locks/*/; do
    lock=${lock%/}; [ -d "$lock" ] && [ "${lock##*/}" != conductor ] || continue
    if [ ! -f "$lock/owner" ]; then
      # A call was killed between its two steps. A younger folder may belong to one that is still between them.
      [ -z "$(find "$lock" -prune -mmin +1 2>/dev/null)" ] || { rmdir "$lock" && echo "SWEPT ${lock##*/} without an owner"; }
      continue
    fi
    owner=$(cat "$lock/owner"); owner=${owner%% *}
    case " $* " in *" $owner "*) continue ;; esac
    rm -f "$lock/owner" && rmdir "$lock" && echo "SWEPT ${lock##*/} of $owner"
  done
  # Without this the next worker of the unit would inherit the start of a wait that died, and with it the limit.
  for mark in "$run"/*/.waits-for-*; do
    [ -f "$mark" ] || continue
    unit=${mark%/*}; unit=${unit##*/}
    case " $* " in *" $unit "*) ;; *) rm -f "$mark" ;; esac
  done
  ;;

conductor)
  [ $# -eq 1 ] && [ -d "$1" ] || die "usage: conductor RUN"
  lock=$1/locks/conductor me=$(session) result=taken
  mkdir -p "$1/locks"
  if ! mkdir "$lock" 2>/dev/null; then
    pid=$(conductor_of "$1") result=taken-over
    if driven "$1"; then
      result=yours; [ "$pid" = "$me" ] || { echo "CONDUCTOR busy $pid"; exit 3; }
    fi
  fi
  echo "pid=$me start=$(start_of "$me") since=$(now)" > "$lock.$$" && mv -f "$lock.$$" "$lock/owner"
  if [ "$result" != yours ]; then
    # Another session may have done the same at this moment. The last one to write keeps the lock.
    pause 2; pid=$(conductor_of "$1")
    [ "$pid" = "$me" ] || { echo "CONDUCTOR busy $pid"; exit 3; }
  fi
  echo "CONDUCTOR $result"
  ;;

release)
  [ $# -eq 1 ] && [ -d "$1" ] || die "usage: release RUN"
  if driven "$1" && [ "$(conductor_of "$1")" = "$(session)" ]; then
    rm -f "$1/locks/conductor/owner" && rmdir "$1/locks/conductor" && echo "CONDUCTOR released"
  else echo "CONDUCTOR not yours"; fi
  ;;

may)
  [ $# -eq 4 ] && [ -d "$1" ] || die "usage: may RUN UNIT push|merge STATE-FILE"
  case $3 in push | merge) ;; *) die "no such step: $3" ;; esac
  control=$1/control.md end=$(($(seconds) + patience))
  while :; do
    hold=$(value "$control" Hold) except=" $(value "$control" Except | tr ',' ' ') "
    case $hold in '' | none | push | merge) ;; *) die "control.md: Hold: $hold (none, push or merge)" ;; esac
    case $except in *" $2 "*) hold=none ;; esac
    [ "$hold" = push ] || { [ "$hold" = merge ] && [ "$3" = merge ]; } || break
    beat "$4"
    [ "$(seconds)" -lt "$end" ] || { echo "MAY waiting: control.md holds every $hold"; exit 3; }
    pause 30
  done
  case $3-$(value "$control" Merge) in
  merge-outside) echo "MAY outside" ;;
  *- | *-run | push-outside) echo "MAY yes" ;;
  *) die "control.md: Merge: $(value "$control" Merge) (run or outside)" ;;
  esac
  ;;

merged)
  [ $# -ge 3 ] && [ $# -le 5 ] || die "usage: merged UNIT OWNER/REPO PR [MINUTES] [CONTROL-FILE]"
  end=$(($(seconds) + ${4:-1440} * 60)) errors=0 conflicts=0
  while [ "$(seconds)" -lt "$end" ]; do
    read -r state sha mergeable <<< "$(pull_request "$2" "$3")"
    case $state in
    MERGED) echo "MERGE-POLL $1 merged $sha"; exit 0 ;;
    CLOSED) echo "MERGE-POLL $1 closed"; exit 0 ;;
    OPEN)
      errors=0
      if [ "$mergeable" = CONFLICTING ]; then conflicts=$((conflicts + 1)); else conflicts=0; fi
      ;;
    *) errors=$((errors + 1)); [ "$errors" -lt 5 ] || { echo "MERGE-POLL $1 error"; exit 0; } ;;
    esac
    [ -z "${5-}" ] || [ "$(value "$5" Merge)" = outside ] || { echo "MERGE-POLL $1 run"; exit 0; }
    [ "$conflicts" -lt 2 ] || { echo "MERGE-POLL $1 conflict"; exit 0; }
    pause 120
  done
  echo "MERGE-POLL $1 timeout"
  ;;

answered)
  [ $# -eq 2 ] || [ $# -eq 3 ] || die "usage: answered UNIT STATE-FILE [MINUTES]"
  [ -f "$2" ] || die "no such file: $2"
  end=$(($(seconds) + ${3:-1440} * 60))
  while [ "$(seconds)" -lt "$end" ]; do
    if [ -n "$(value "$2" Answer)" ] && [ -n "$(value "$2" Answered)" ]; then echo "ANSWERED $1"; exit 0; fi
    pause 15
  done
  echo "ANSWER-TIMEOUT $1"
  ;;

driven)
  [ $# -eq 1 ] && [ -f "$1/.loop-state.md" ] || die "usage: driven RUN, the folder of a run"
  if driven "$1"; then echo "DRIVEN yes $(now)"; else echo "DRIVEN no $(now)"; fi
  ;;

after)
  [ $# -eq 1 ] && [ -f "$1/.loop-state.md" ] || die "usage: after RUN, the folder of a run"
  # A cancelled run never goes on, even if its session stays open.
  while ! cancelled "$1" && driven "$1"; do pause 60; done
  left=$(open_units "$1")
  if cancelled "$1"; then echo "AFTER finished"
  elif ! approved "$1"; then echo "AFTER not started"
  elif [ -n "$left" ]; then echo "AFTER stopped: $left"; else echo "AFTER finished"; fi
  ;;

beat) [ $# -eq 1 ] || die "usage: beat STATE-FILE"; beat "$1" ;;
*) die "unknown command: ${command:-none}. The header of this script lists them" ;;
esac
