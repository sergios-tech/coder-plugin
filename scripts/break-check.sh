#!/usr/bin/env bash
# Break the code for the length of one test run, to see whether the tests notice.
#
#   break-check.sh [--dir CHECKOUT] [--timeout SECONDS] --patch FILE -- COMMAND [ARG...]
#   break-check.sh [--dir CHECKOUT] --restore
#
# Applies the patch to the working files, runs the command in CHECKOUT (default: the current folder)
# and puts every file back byte for byte with its mode: also when the command fails, changes the file
# itself or hangs (--timeout, default 100), and when this script is interrupted. Killed hard, it leaves
# the saved files in the git folder; the next call, or --restore alone, puts them back first. A broken
# file that someone has changed since is kept in the git folder too, and named in a line "KEPT".
#
# Paths in the patch are relative to the repository root, as `git diff` prints them. Line counts and
# line ends may be wrong. Uncommitted, new and ignored files work too; the index is never touched.
# A second call in the same checkout waits for the first. What else the command writes stays.
#
# Tools that go by the time of a file never see it stale: a whole second lies between what was built
# before and the broken file, and between what was built from that and the file put back. So the files
# come back with a new modification time.
#
# Prints the break, the end of the output and a verdict. Exit: 0 the command failed, 1 it passed all the
# same, 2 nothing was checked (wrong call, patch refused, command not found) or a file could not be put
# back, 3 it took too long.
set -u

die() { echo "break-check: $*" >&2; exit 2; }
need() { [ "$#" -ge 2 ] && [ -n "$2" ] || die "$1 needs a value"; }

dir=. limit=100 patch='' restore=''
while [ "$#" -gt 0 ]; do
  case "$1" in
    --dir) need "$@"; dir=$2; shift 2 ;;
    --timeout) need "$@"; limit=$2; shift 2 ;;
    --patch) need "$@"; patch=$2; shift 2 ;;
    --restore) restore=1; shift ;;
    --) shift; break ;;
    *) die "unknown argument: $1" ;;
  esac
done
case $limit in *[!0-9]* | 0*) die "--timeout takes whole seconds, not $limit" ;; esac
if [ -n "$restore" ]; then
  [ -z "$patch" ] && [ "$#" -eq 0 ] || die "--restore goes only with --dir"
else
  [ -n "$patch" ] && [ "$#" -gt 0 ] || die "usage: break-check.sh [--dir CHECKOUT] [--timeout SECONDS] --patch FILE -- COMMAND [ARG...]"
  [ -f "$patch" ] || die "no such patch: $patch"
  case $patch in /*) ;; *) patch=$PWD/$patch ;; esac
fi
folder=$(cd -- "$dir" 2>/dev/null && pwd) || die "no such folder: $dir"
root=$(git -C "$folder" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $dir"
cd -- "$root" || exit 2
store=$(git rev-parse --git-path break-check)
case $store in /*) ;; *) store=$root/$store ;; esac
lock=$store.lock nl=$'\n' tab=$'\t'

pause() { sleep "${BREAK_CHECK_PAUSE:-1}"; }
start_of() { # changes when the number is given to another process; nothing for one that has ended
  if [ -r "/proc/$1/stat" ]; then sed -n '/) [ZX] /!s/.*) //p' "/proc/$1/stat" 2>/dev/null | cut -d ' ' -f 20
  else ps -o lstart= -p "$1" 2>/dev/null | tr -s ' ' '_'; fi
}
alive() { # a file with a process number and its start
  local pid='' start=''
  [ -f "$1" ] && read -r pid start < "$1"
  [ -n "$start" ] && [ "$(start_of "$pid")" = "$start" ]
}
stop() { # a process group: ask, then force
  local n=0
  kill -TERM -- "-$1" 2>/dev/null || return 0
  while kill -0 -- "-$1" 2>/dev/null && [ "$n" -lt 20 ]; do sleep 0.1; n=$((n + 1)); done
  kill -KILL -- "-$1" 2>/dev/null
}

# ---- saving and putting back. File number N has saved/N.name, its path, with saved/N.file, the original,
# or saved/N.new, the first folder that did not exist (or the file itself), and saved/N.broken.
save() { # number, path
  local at=$store/part/$1 top=$2
  printf '%s' "$2" > "$at.name" || return 1
  if [ -e "$2" ]; then cp -p -- "$2" "$at.file" && cmp -s -- "$2" "$at.file"; return; fi
  while [ "${top%/*}" != "$top" ] && [ ! -e "${top%/*}" ]; do top=${top%/*}; done
  printf '%s' "$top" > "$at.new"
}
put_back() { # prints the paths; 1 if one could not be put back
  local n=0 at name path top kept failed=0
  while at=$store/saved/$n; [ -f "$at.name" ]; do
    n=$((n + 1)) name=$(cat "$at.name") path=$root/$(cat "$at.name")
    # Someone may have edited the file since it was broken. Keep that version.
    if [ -f "$at.broken" ] && [ -f "$path" ] && ! cmp -s "$path" "$at.broken" && ! cmp -s "$path" "$at.file"; then
      mkdir -p "$store-kept" && kept=$(mktemp "$store-kept/${name##*/}.XXXXXX") && cat "$path" > "$kept" &&
        echo "KEPT $kept: $name as it was found, changed since the break"
    fi
    if [ -f "$at.new" ]; then
      top=$root/$(cat "$at.new")
      rm -f -- "$path"
      while [ "$path" != "$top" ]; do path=${path%/*}; rmdir -- "$path" 2>/dev/null || break; done
    elif [ -f "$at.file" ]; then
      # mv goes into a folder that has the file's name. It replaces anything else, a link too.
      [ ! -d "$path" ] || { mkdir -p "$store-kept" && mv -- "$path" "$(mktemp -d "$store-kept/folder.XXXXXX")/"; }
      if ! { mkdir -p -- "${path%/*}" && mv -f -- "$at.file" "$path"; }; then
        echo "NOT PUT BACK: $name. The original is $at.file" >&2; failed=1; continue
      fi
    fi
    echo "$name"
  done
  return "$failed"
}
renew() { # the time of the files that were put back
  local n=0
  while [ -f "$store/saved/$n.name" ]; do touch -c -- "$root/$(cat "$store/saved/$n.name")" 2>/dev/null; n=$((n + 1)); done
}

mine='' group='' lost=''
finish() { # stop the command, put the files back, release the checkout; can be called twice
  local back
  trap '' INT TERM HUP
  [ -n "$mine" ] || return 0
  [ -z "$group" ] || stop "$group"
  group=''
  if [ -d "$store/saved" ]; then
    back=$(put_back) || lost=1
    printf '%s\n' "$back" | grep '^KEPT ' >&2
    [ -z "$lost" ] || { mine=''; rm -f -- "$lock"; return; }
    pause
    renew
  fi
  rm -rf -- "$store"
  rm -f -- "$lock"
  mine=''
}
# shellcheck disable=SC2329
leave() { finish; [ -n "$lost" ] || echo "break-check: interrupted; no break is left behind" >&2; exit "$1"; }
trap finish EXIT
trap 'leave 130' INT
trap 'leave 143' TERM
trap 'leave 129' HUP

# ---- one check at a time
# The lock is a file that the shell creates only if it does not exist. mv and mkdir are no help here: a folder
# has no owner until somebody writes one into it, and not every mv is safe when two calls use one name.
owner() { cat "$lock" 2>/dev/null; }
create() { (set -C; echo "$me" > "$1") 2>/dev/null; }
take_over() { # from the owner $1, who has ended: only one of those who wait can make this file
  local sign=$lock.${1%% *} rc=1
  if ! create "$sign"; then
    sleep 0.2; stuck=$((stuck + 1))
    # Whoever made it was killed before going on.
    [ "$stuck" -lt 50 ] || { stuck=0; alive "$sign" || rm -f -- "$sign"; }
    return 1
  fi
  # The lock may have a new owner since $1 was read.
  if [ "$(owner)" = "$1" ]; then echo "$me" > "$lock" && rc=0; fi
  rm -f -- "$sign"
  return "$rc"
}
waited=0 stuck=0 none=0 me="$$ $(start_of $$)"
[ -w "${store%/*}" ] || die "cannot write to ${store%/*}"
while ! create "$lock"; do
  last=$(owner)
  if [ -z "$last" ]; then # just released, or not written yet; if it stays so, its owner was killed
    none=$((none + 1)); sleep 0.1
    [ "$none" -lt 50 ] || { none=0; [ ! -f "$lock" ] || [ -s "$lock" ] || echo "0 none" > "$lock"; }
    continue
  fi
  none=0
  if alive "$lock"; then
    [ "$waited" -lt "$limit" ] || die "another check is still running in this checkout"
    waited=$((waited + 1)); sleep 1
  elif take_over "$last"; then break
  fi
done
mine=1

# ---- what an earlier one left behind
found=''
if [ -d "$store" ]; then
  if alive "$store/command"; then stop "$(cut -d ' ' -f 1 "$store/command")"; fi
  if [ -d "$store/saved" ]; then
    found=$(put_back) || { printf '%s\n' "$found" | grep '^KEPT ' >&2; mine=''; rm -f -- "$lock"; exit 2; }
    echo "PUT BACK after an interrupted check:"
    printf '%s\n' "$found" | sed 's/^/  /'
    pause
    renew
  fi
  rm -rf -- "$store"
fi
mkdir "$store" || die "cannot write to $store"
if [ -n "$restore" ]; then
  [ -n "$found" ] || echo "nothing to put back"
  exit 0
fi

# ---- does the patch fit, and what does it touch?
{ cat "$patch" && { [ -z "$(tail -c 1 "$patch")" ] || echo; }; } > "$store/patch"
fit='' how=''
for how in '' '--recount' '--ignore-whitespace' '--recount --ignore-whitespace'; do
  # shellcheck disable=SC2086
  if git apply --unidiff-zero --whitespace=nowarn $how --check "$store/patch" 2>> "$store/why"; then fit=1; break; fi
done
[ -n "$fit" ] || die "the patch does not fit:$nl$(sort -u "$store/why" | head -n 6)"
# The second call reads the patch backwards and so names what a renamed file was called before.
# shellcheck disable=SC2086
{ git apply $how --numstat -z "$store/patch" && git apply $how -R --numstat -z "$store/patch"; } > "$store/names" || die "cannot read the patch"
names=$nl
while IFS= read -r -d '' name; do
  name=${name#*"$tab"}; name=${name#*"$tab"}
  case $name in '' | /* | *"$nl"*) die "refused: a file name that is empty, absolute or has a line break" ;; esac
  case /$name/ in */../* | */.git/*) die "refused, outside the working files: $name" ;; esac
  part=$name
  while :; do
    [ ! -L "$part" ] || die "refused, a symbolic link: $part"
    case $part in */*) part=${part%/*} ;; *) break ;; esac
  done
  [ ! -e "$name" ] || [ -f "$name" ] || die "refused, not a file: $name"
  case $names in *"$nl$name$nl"*) ;; *) names=$names$name$nl ;; esac
done < "$store/names"

# ---- break
pause
mkdir "$store/part" && count=0 || exit 2
while IFS= read -r name; do
  [ -n "$name" ] || continue
  save "$count" "$name" || die "cannot save $name; nothing was changed"
  count=$((count + 1))
done <<EOF
$names
EOF
mv -- "$store/part" "$store/saved" || exit 2
# shellcheck disable=SC2086
git apply --unidiff-zero --whitespace=nowarn $how "$store/patch" 2> "$store/why" || die "the patch does not fit: $(cat "$store/why")"
n=0 changed=''
while at=$store/saved/$n; [ -f "$at.name" ]; do
  n=$((n + 1)) name=$(cat "$at.name") old=$at.file new=$at.broken
  if [ -f "$name" ]; then cp -- "$name" "$at.broken"; else new=/dev/null; fi
  [ -f "$old" ] || old=/dev/null
  if [ "$old" != /dev/null ] && cmp -s "$old" "$new"; then continue; fi
  changed=1
  echo "BREAK $name"
  git diff --no-index --no-color --no-ext-diff --no-textconv -U0 -- "$old" "$new" 2>/dev/null | sed '1,/^+++ /d' | head -n 40 | LC_ALL=C cut -b 1-300
done
[ -n "$changed" ] || die "the patch changes nothing"

# ---- run, in a process group of its own, so that all of it can be stopped
# It waits until its number is noted. Else nobody could stop it if this script were killed right now.
set -m
(while [ ! -s "$store/command" ]; do kill -0 $$ 2>/dev/null || exit 1; sleep 0.1; done
  cd -- "$folder" && exec "$@") < /dev/null > "$store/output" 2>&1 &
group=$!
set +m
echo "$group $(start_of "$group")" > "$store/command"
rc='' SECONDS=0
while kill -0 "$group" 2>/dev/null; do
  [ "$SECONDS" -le "$limit" ] || { rc=late; break; }
  sleep 0.1
done
[ -n "$rc" ] || { wait "$group" 2>/dev/null; rc=$?; }
end=$(tail -n 60 "$store/output" | LC_ALL=C cut -b 1-300)
finish 2>&1
[ -z "$lost" ] || exit 2
echo "OUTPUT, the end of it:"
printf '%s\n' "$end"
case $rc in
  late) echo "TOO LONG: stopped after $limit seconds. This says nothing about the tests."; exit 3 ;;
  126 | 127) echo "NOT RUN: a command was not found or can't be executed (exit $rc)."; exit 2 ;;
  0) echo "NOT NOTICED: the command passed with the break in place."; exit 1 ;;
  *) echo "NOTICED: the command failed (exit $rc). It proves a test if that test's own assertion failed above, not if the code no longer loads."; exit 0 ;;
esac
