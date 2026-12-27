#!/usr/bin/env bash
# Keeps the books of a task run: what is done, what can run next, and one commit per task.
#   task-run.sh find                              unfinished lists of the current project
#   task-run.sh open LIST                         start a run or go on with it
#   task-run.sh start LIST N [NOTE]               task N begins; writes its brief
#   task-run.sh changes LIST                      files changed since the run began
#   task-run.sh commit LIST N MESSAGE LOG -- FILE...   commit these files; task N is done
#   task-run.sh done LIST N RECORD LOG            task N is done without a commit
#   task-run.sh fail LIST N NOTE [-- FILE...]     task N failed; saves the edits as a patch, takes them out
#   task-run.sh approve LIST N TEXT               write the user's approval into the list
#   task-run.sh summary LIST                      the result of the run
#
# LIST is a TASKS.md or its folder. The ledger, .tasks-state.md, lies beside the list, or in
# ~/.local/state/sergios-tech/tasks/<project>/ when the list lies in a repository.
# Exit 0: done. 1: git refused. 2: wrong call. 3: not allowed now; the message says why.
# shellcheck disable=SC2030,SC2031
set -u
export GIT_OPTIONAL_LOCKS=0

die() { local code=$1; shift; echo "task-run: $*" >&2; exit "$code"; }
line() { printf '%s' "$*" | tr '\n\r\t|' '   /'; }
slug() { printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//'; }
now() { date '+%Y-%m-%d %H:%M'; }
state=${HOME:?}/.local/state/sergios-tech/tasks
here=$(cd "$(dirname "$0")" && pwd)

project_of() { # folder -> the name of its project
  local top; top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || top=$1
  top=$(slug "${top##*/}"); echo "${top:-project}"
}

# ---- the list

# The lines of task N: its own line and what is indented below it.
task_text() {
  awk -v want="$1" '
    /^- \[[ xX]\] *[0-9]+\./ && !fence { n = $0; sub(/^- \[.\] */, "", n); on = (n + 0 == want) }
    /^[^ \t]/ && !/^- \[/ && !/^\|/ && !fence { on = 0 }
    /^[ \t]*```/ { fence = !fence }
    on' "$list"
}
field() { task_text "$1" | tr -d '\r' | sed -n "s/^[[:space:]]*[-*]*[[:space:]]*\**$2:\**[[:space:]]*//p"; }
# number, box, tags, title, separated by tabs
tasks() {
  awk '
    /^[ \t]*```/ { fence = !fence }
    !fence && /^- \[[ xX]\] *[0-9]+\./ {
      sub(/\r$/, ""); box = substr($0, 4, 1) == " " ? "open" : "ticked"
      rest = $0; sub(/^- \[.\] */, "", rest); n = rest + 0; sub(/^[0-9]+\. */, "", rest); tags = ""
      while (match(rest, /^\[[^]]*\] */)) { tag = substr(rest, 1, RLENGTH); sub(/ *$/, "", tag); tags = tags tag; rest = substr(rest, RLENGTH + 1) }
      # Tags count at the end of the line too: a list by hand may have them there.
      while (match(rest, / \[(approval|hard|small|parallel)\] *$/)) { tag = substr(rest, RSTART + 1); sub(/ *$/, "", tag); tags = tag tags; rest = substr(rest, 1, RSTART - 1); sub(/ *$/, "", rest) }
      gsub(/[|\t]/, "/", rest)
      print n "\t" box "\t" (tags == "" ? "-" : tags) "\t" rest
    }' "$list"
}

# ---- the ledger

row() { awk -F ' *[|] *' -v n="$1" -v f="$2" '/^## Log/ { exit } $2 == n { print $f; exit }' "$ledger"; }
status() { row "$1" 4; }
set_row() { # number, status, record, time
  N=$1 S=$2 R=$3 T=$4 awk -F ' *[|] *' '
    $2 == ENVIRON["N"] { print "| " $2 " | " $3 " | " ENVIRON["S"] " | " ENVIRON["R"] " | " ENVIRON["T"] " |"; next }
    { print }' "$ledger" > "$ledger.new" && mv -f "$ledger.new" "$ledger"
}
add_log() { printf -- '- %s\n' "$(line "$*")" >> "$ledger"; }
rewrite_list() { cat "$ledger.list" > "$list" && rm -f "$ledger.list"; }
tick() {
  awk -v want="$1" '
    /^[ \t]*```/ { fence = !fence }
    !fence && /^- \[ \] *[0-9]+\./ { n = $0; sub(/^- \[ \] */, "", n); if (n + 0 == want) sub(/^- \[ \]/, "- [x]") }
    { print }' "$list" > "$ledger.list" && rewrite_list
}

load() { # LIST -> list, run, ledger
  [ -d "$1" ] && set -- "${1%/}/TASKS.md"
  [ -f "$1" ] && [ -r "$1" ] || die 2 "no list at $1"
  local folder; folder=$(cd "$(dirname "$1")" && pwd -P) || exit 2
  list=$folder/${1##*/}; run=$folder
  if git -C "$folder" rev-parse --show-toplevel >/dev/null 2>&1; then
    run=$state/$(project_of "$folder")/run-$(printf '%s' "$list" | cksum | cut -d ' ' -f 1)
  fi
  ledger=$run/.tasks-state.md
}
known() { # N must be in the ledger
  [ -f "$ledger" ] || die 3 "open the list first"
  [ -n "$(status "$1")" ] || die 3 "task $1 is not in the ledger"
}
settled() { # is task N done, by the ledger or by its box?
  [ "$(status "$1")" = DONE ] || tasks | grep -q "^$1	ticked"
}
unmet() { # the tasks that N still waits for
  local d
  for d in $(field "$1" Depends | tr -cs '0-9' ' '); do settled "$d" || printf '%s ' "$d"; done
}
needs_approval() { tasks | grep "^$1	" | cut -f 3 | grep -qF '[approval]' && [ -z "$(field "$1" Approved)" ]; }
repos() { sed -n 's/^Repository: \(.*\) at [^ ]*$/\1/p' "$ledger"; }

# Prints the task to run now, and those that can't run yet.
next() {
  local n box tags title first='' wave='' files=' ' f s names
  while IFS=$'\t' read -r n box tags title; do
    [ "$box" = open ] || continue
    s=$(status "$n")
    case $s in IN_PROGRESS) first=$n; echo "NEXT $n $tags $title (in progress, $(row "$n" 6))"; break ;; esac
  done < <(tasks)
  while IFS=$'\t' read -r n box tags title; do
    [ "$box" = open ] && [ "$(status "$n")" = PENDING ] || continue
    if [ -n "$(unmet "$n")" ]; then echo "WAITS $n for $(unmet "$n")"; [ -z "$wave" ] || wave="$wave end"; continue; fi
    if needs_approval "$n"; then echo "UNAPPROVED $n $title"; [ -z "$wave" ] || wave="$wave end"; continue; fi
    if [ -z "$first" ]; then
      first=$n; echo "NEXT $n $tags $title"
      case $tags in *'[parallel]'*) wave=$n ;; esac
    else
      case "$wave:$tags" in :* | *end:*) continue ;; *'[parallel]'*) ;; *) wave="$wave end"; continue ;; esac
      wave="$wave $n"
    fi
    # A task joins the wave only when it names its files, without patterns or folders, and shares none.
    names=$(field "$n" Files | awk '
      /`/ { k = split($0, part, "`"); for (i = 2; i <= k; i += 2) print part[i]; next }
      { gsub(/\([^)]*\)|,/, " "); for (i = 1; i <= NF; i++) print $i }')
    case "$names" in '' | *'*'* | */ | */$'\n'*) wave="${wave% "$n"} end" ;; esac
    while IFS= read -r f; do
      case $files in *" $f "*) wave="${wave% "$n"} end" ;; esac
      files="$files$f "
    done <<< "$names"
  done < <(tasks)
  wave=${wave%% end*}
  case $wave in *' '*) echo "WAVE $wave" ;; esac
  [ -n "$first" ] || echo "NEXT none"
}

# ---- git

# FILE -> top and rel: its repository and its path there. Works for deleted files too.
locate() {
  local path=$1 rest='' dir
  case $path in /*) ;; *) path=$(repos | head -1)/$path ;; esac
  dir=$(dirname "$path"); rest=$(basename "$path")
  while [ ! -d "$dir" ]; do rest=$(basename "$dir")/$rest; dir=$(dirname "$dir"); done
  top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || die 2 "$1 is in no repository; record the task with done"
  rel=$(git -C "$dir" rev-parse --show-prefix)$rest
}
was_dirty() { grep -qxF "Changed before the run: $1" "$ledger"; }
changed_in() { # repository -> the paths of its changed files, one per line
  git -C "$1" -c core.fsmonitor=false -c core.quotePath=false status --porcelain -z --no-renames --untracked-files=all |
    while IFS= read -r -d '' entry; do printf '%s\n' "$1/${entry:3}"; done
}
changes() {
  local repo path
  repos | while IFS= read -r repo; do
    [ -d "$repo" ] || continue
    changed_in "$repo" | while IFS= read -r path; do
      [ "$path" = "$list" ] || was_dirty "$path" || echo "CHANGED $path"
    done
  done
}

# Calls "$1 <repository> <path>..." once for each repository that holds one of the files.
by_repository() {
  local action=$1 file tops='' t i; shift
  local all_top=() all_rel=() some=()
  for file in "$@"; do
    locate "$file"
    all_top+=("$top"); all_rel+=("$rel")
    case "$tops" in *"$top"$'\n'*) ;; *) tops="$tops$top"$'\n' ;; esac
  done
  while IFS= read -r t; do
    [ -n "$t" ] || continue
    some=()
    for i in "${!all_top[@]}"; do [ "${all_top[$i]}" = "$t" ] && some+=("${all_rel[$i]}"); done
    "$action" "$t" "${some[@]}" || return 1
  done <<< "$tops"
}
commit_in() {
  local repo=$1 sha old out; shift
  git --literal-pathspecs -C "$repo" add -A -- "$@" || return 1
  if ! out=$(git --literal-pathspecs -C "$repo" commit -q -m "$message" -- "$@" 2>&1); then
    git --literal-pathspecs -C "$repo" reset -q -- "$@" >/dev/null 2>&1
    printf '%s\n' "$out" | tail -n 20 >&2
    return 1
  fi
  sha=$(git -C "$repo" rev-parse --short HEAD)
  [ "$(repos | wc -l)" -le 1 ] || sha=${repo##*/}@$sha
  old=$(row "$number" 5)
  case $old in *[0-9a-f]*) sha="$old, $sha" ;; esac
  set_row "$number" IN_PROGRESS "$sha" "$(row "$number" 6)"
}
set_aside_in() {
  local repo=$1 file index patch base copies=1 mine=(); shift
  for file in "$@"; do
    if was_dirty "$repo/$file"; then echo "LEFT $repo/$file, it was changed before the run"; else mine+=("$file"); fi
  done
  [ "${#mine[@]}" -gt 0 ] || return 0
  index=$run/.index.$$; patch=$run/task-$number-${repo##*/}.patch
  while [ -e "$patch" ]; do copies=$((copies + 1)); patch=$run/task-$number-${repo##*/}-$copies.patch; done
  base=$(git -C "$repo" rev-parse --verify --quiet HEAD) || base=$(git -C "$repo" hash-object -t tree /dev/null)
  (
    export GIT_INDEX_FILE=$index
    git -C "$repo" read-tree "$base" &&
      for file in "${mine[@]}"; do git --literal-pathspecs -C "$repo" add -A -- "$file" 2>/dev/null; done
    git -C "$repo" diff --cached --binary --no-ext-diff --no-textconv --no-color --src-prefix=a/ --dst-prefix=b/ "$base" > "$patch"
  )
  rm -f "$index"
  if [ ! -s "$patch" ]; then rm -f "$patch"; return 0; fi
  # Taking the patch back out restores the files exactly. If that can't be done cleanly, nothing is touched.
  if git -C "$repo" apply -R --whitespace=nowarn "$patch" 2>/dev/null; then
    echo "SET ASIDE $patch"; saved="$saved $patch"
  else
    echo "LEFT the edits of task $number in $repo; they could not be taken out"; rm -f "$patch"
  fi
}

# ---- commands

command=${1-}; [ $# -gt 0 ] && shift
case $command in
find)
  [ $# -eq 0 ] || die 2 "find takes no argument"
  lists=$state/$(project_of "$PWD")
  {
    [ -f TASKS.md ] && echo "$PWD/TASKS.md"
    # shellcheck disable=SC2012
    ls -t "$lists"/*/TASKS.md 2>/dev/null
    sed -n 's/^Source: //p' "$lists"/run-*/.tasks-state.md 2>/dev/null
  } | awk '!seen[$0]++' | while IFS= read -r list; do
    [ -f "$list" ] || continue
    open=$(tasks | awk -F '\t' '$2 == "open" { n++ } END { print n + 0 }')
    [ "$open" -eq 0 ] || echo "$open of $(tasks | wc -l | tr -d ' ') open: $list"
  done
  ;;

open)
  [ $# -eq 1 ] || die 2 "usage: open LIST"
  load "$1"
  problems=$("$here/check-tasks.sh" "$list" | grep '^PROBLEM')
  if fatal=$(printf '%s\n' "$problems" | grep -E 'used twice|needs a number|no tasks'); then
    echo "$fatal" | head -5 >&2; die 3 "the list can't be run like this"
  fi
  # Such a list is sound when everything in it is blocked. Run, it would end as "all tasks done".
  [ -n "$(tasks)" ] || die 3 "no tasks in the list yet"
  mkdir -p "$run" || exit 2
  if [ ! -f "$ledger" ]; then
    {
      echo "# Task run"; echo; echo "Source: $list"; echo "Started: $(now)"
      found=$(sed '/^- \[/,$d' "$list" | tr -d '`*\r' | sed -n 's/^[-* ]*Repository:[^/]*\(\/.*\)$/\1/p')
      [ -n "$found" ] || found=$(git rev-parse --show-toplevel 2>/dev/null)
      printf '%s\n' "$found" | while IFS= read -r repo; do
        [ -d "$repo" ] || repo=${repo%% *}
        repo=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) || continue
        echo "Repository: $repo at $(git -C "$repo" rev-parse --verify --quiet HEAD || echo none)"
        changed_in "$repo" | while IFS= read -r path; do [ "$path" = "$list" ] || echo "Changed before the run: $path"; done
      done
      printf '\n## Progress\n\n| # | Task | Status | Commit | Completed |\n|---|---|---|---|---|\n'
      tasks | awk -F '\t' '$2 == "open" { print "| " $1 " | " $4 " | PENDING | - | - |" }'
      printf '\n## Log\n\n'
    } > "$ledger.new" && mv -f "$ledger.new" "$ledger" || exit 2
    echo "STARTED $ledger"
  else
    # Tasks that were added to the list since then.
    tasks | while IFS=$'\t' read -r n box tags title; do
      [ "$box" = open ] && [ -z "$(status "$n")" ] || continue
      N="| $n | $title | PENDING | - | - |" awk '/^\|/ { t = 1 } t && !/^\|/ { print ENVIRON["N"]; t = 0 } { print }' "$ledger" > "$ledger.new" &&
        mv -f "$ledger.new" "$ledger"
    done
    # A file that the user has committed since then holds nobody's open work any more, so its note goes. In a
    # repository that can't be read every note stays.
    repos | while IFS= read -r repo; do
      if git -C "$repo" status --porcelain > /dev/null 2>&1; then changed_in "$repo"
      else sed -n 's/^Changed before the run: //p' "$ledger" | grep -F "$repo/"; fi
    done | awk '
      side == 1 { still[$0] = 1; next }
      index($0, note) != 1 || (substr($0, length(note) + 1) in still)
      ' note='Changed before the run: ' side=1 - side=2 "$ledger" > "$ledger.new" && mv -f "$ledger.new" "$ledger"
    echo "RESUMED $ledger"
  fi
  [ -z "$problems" ] || printf '%s\n' "$problems" | head -10
  repos | while IFS= read -r repo; do
    branch=$(git -C "$repo" symbolic-ref --quiet --short HEAD || echo "no branch")
    default=$(git -C "$repo" symbolic-ref --quiet --short refs/remotes/origin/HEAD); default=${default#origin/}
    note=''
    case "$branch" in "$default" | main | master | trunk) note=' (default branch)' ;; esac
    echo "REPOSITORY $repo on $branch$note, $(grep -cF "Changed before the run: $repo/" "$ledger") files were changed before the run"
  done
  awk -F ' *[|] *' '/^## Log/ { exit } $4 ~ /^[A-Z_]+$/ { n[$4]++ } END { for (s in n) print "COUNT " s " " n[s] }' "$ledger"
  next
  ;;

start)
  [ $# -eq 2 ] || [ $# -eq 3 ] || die 2 "usage: start LIST N [NOTE]"
  load "$1"; n=$2; note=${3-}; known "$n"
  settled "$n" && die 3 "task $n is done already"
  [ -z "$(unmet "$n")" ] || die 3 "task $n waits for $(unmet "$n")"
  needs_approval "$n" && die 3 "task $n needs the user's approval"
  [ "$(status "$n")" != IN_PROGRESS ] || [ -n "$note" ] || note="An earlier attempt was interrupted and may have left edits."
  brief=$run/task-$n.md
  {
    awk '/^- \[/ || /^## Tasks/ { exit } /^## / { skip = /^## Blocked on you/ } !skip' "$list"
    printf '## Your task\n\n'; task_text "$n"
    ids=$(field "$n" Covers | tr -d '`*' | tr ',' '\n' | sed 's/^ *//; s/ *$//' | grep .)
    if [ -n "$ids" ]; then
      printf '\n## What the demands ask\n\n'
      IDS=$ids awk -F ' *[|] *' '
        BEGIN { k = split(ENVIRON["IDS"], id, "\n"); for (i = 1; i <= k; i++) want[id[i]] = 1 }
        /^## / { on = /^## Coverage/ } on && ($2 in want) { print "- " $2 ": " $3 }' "$list"
    fi
    for skill in $(field "$n" Skills | tr -d '`' | tr ',' ' '); do
      where=$(repos | head -1)
      if found=$("$here/find-skill.sh" "${where:-.}" "$skill"); then printf '\nBefore your first edit, read %s and follow it.\n' "$found"
        # Read as a file, a skill still has these names where a session would have put the folders.
        # shellcheck disable=SC2016
        for name in '${CLAUDE_PLUGIN_ROOT}' '${CLAUDE_SKILL_DIR}'; do
          grep -qF "$name" "$found" || continue
          case $name in *PLUGIN*) folder=${found%/skills/*} ;; *) folder=${found%/*} ;; esac
          printf 'In it, %s stands for %s\n' "$name" "$folder"
        done
      else echo "MISSING SKILL $skill" >&2; fi
    done
    [ -n "$(repos)" ] || printf '\nThese files are in no repository. Before you change or delete one, copy it to %s, with its folders.\n' "$run/backup-$n"
    before=$(changes)
    if [ -n "$note$before" ]; then
      printf '\n## Where this starts\n\n%s\n' "$note"
      [ -z "$before" ] || printf '\nAlready changed in the working tree:\n\n%s\n' "$before"
    fi
  } > "$brief" || exit 2
  # After a failure the column holds its text, not the commits of the task.
  record=$(row "$n" 5); [ "$(status "$n")" != ERROR ] || record=-
  set_row "$n" IN_PROGRESS "$record" "began $(now)"
  echo "BRIEF $brief"
  echo "TASK $n $(tasks | grep "^$n	" | cut -f 3,4 | tr '\t' ' ')"
  task_text "$n" | grep -E '^[[:space:]]*[-*]*[[:space:]]*\**(Files|Tests|Verify|Done when|Approved):'
  ;;

changes) [ $# -eq 1 ] || die 2 "usage: changes LIST"; load "$1"; [ -f "$ledger" ] || die 3 "open the list first"; changes ;;

commit)
  [ $# -ge 6 ] && [ "$5" = -- ] || die 2 "usage: commit LIST N MESSAGE LOG -- FILE..."
  load "$1"; number=$2 message=$3 log=$4; shift 5; known "$number"
  [ "$(status "$number")" = IN_PROGRESS ] || die 3 "task $number has not been started"
  [ -n "$message" ] || die 2 "the message is empty"
  for file in "$@"; do
    locate "$file"
    was_dirty "$top/$rel" && die 3 "$top/$rel was changed before the run; committing it would mix two people's work"
  done
  by_repository commit_in "$@" || die 1 "nothing more was committed for task $number"
  tick "$number"
  set_row "$number" DONE "$(row "$number" 5)" "$(now)"
  add_log "$number DONE $(row "$number" 5): $log"
  echo "COMMITTED $(row "$number" 5)"
  changes
  next
  ;;

done)
  [ $# -eq 4 ] || die 2 "usage: done LIST N RECORD LOG"
  load "$1"; known "$2"
  [ "$(status "$2")" = IN_PROGRESS ] || die 3 "task $2 has not been started"
  tick "$2"; set_row "$2" DONE "$(line "$3")" "$(now)"; add_log "$2 DONE $3: $4"
  next
  ;;

fail)
  [ $# -eq 3 ] || { [ $# -ge 5 ] && [ "$4" = -- ]; } || die 2 "usage: fail LIST N NOTE [-- FILE...]"
  load "$1"; number=$2 note=$3 saved=''; known "$number"
  settled "$number" && die 3 "task $number is done"
  if [ $# -gt 3 ]; then shift 4; by_repository set_aside_in "$@"; fi
  set_row "$number" ERROR "$(line "$note")" "$(now)"
  add_log "$number ERROR: $note${saved:+; edits saved in$saved}"
  changes
  next
  ;;

approve)
  [ $# -eq 3 ] && [ -n "$3" ] || die 2 "usage: approve LIST N TEXT"
  load "$1"; [ -n "$(task_text "$2")" ] || die 3 "task $2 is not in the list"
  mkdir -p "$run" || exit 2
  TEXT="  - Approved: $(date +%Y-%m-%d), $(line "$3")" awk -v want="$2" '
    /^[ \t]*```/ { fence = !fence }
    { print }
    !fence && /^- \[[ xX]\] *[0-9]+\./ { n = $0; sub(/^- \[.\] */, "", n); if (n + 0 == want) print ENVIRON["TEXT"] }' "$list" > "$ledger.list" && rewrite_list
  echo "APPROVED $2"
  ;;

summary)
  [ $# -eq 1 ] || die 2 "usage: summary LIST"
  load "$1"; [ -f "$ledger" ] || die 3 "open the list first"
  sed -n '/^| [0-9]/p; /^## Log/,$p' "$ledger"
  sed -n 's/^Repository: \(.*\) at \([^ ]*\)$/\1 \2/p' "$ledger" | while IFS= read -r entry; do
    repo=${entry% *} base=${entry##* }
    [ "$base" = none ] || echo "SINCE $(git -C "$repo" rev-parse --short "$base"): $(git -C "$repo" rev-list --count "$base..HEAD") commits in $repo"
  done
  changes
  total=$(tasks | wc -l | tr -d ' ') finished=0 failed=0
  while IFS=$'\t' read -r n box tags title; do
    if settled "$n"; then finished=$((finished + 1)); elif [ "$(status "$n")" = ERROR ]; then failed=$((failed + 1)); fi
  done < <(tasks)
  if [ "$finished" -eq "$total" ]; then echo "TASKS DONE ($finished of $total): $list"
  else echo "TASKS STOPPED ($finished of $total done, $failed failed): $list"; fi
  ;;

*) die 2 "unknown command: ${command:-none}. The header of this script lists them" ;;
esac
