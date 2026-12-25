#!/usr/bin/env bash
# What a coder-loop run left behind, and copies of the project to try a remedy on.
#   retro.sh runs [CHECKOUT]             the runs of this repository in ~/.local/state/sergios-tech/loops/,
#                                        the latest first: RUN <folder> | <state> | <n> units | <last change>
#   retro.sh facts RUN                   the facts of a run, one per line (below)
#   retro.sh copy RUN CHECKOUT [COMMIT]  a copy of the project, without COMMIT as its files are now;
#                                        prints its folder, RUN/retro/copy-<n>
#   retro.sh try COPY COMMAND [ARG...]   run a command in a copy; ends with EXIT <code>, <n> s
#   retro.sh patch COPY NUMBER           what was edited in a copy, as RUN/retro/NUMBER.patch, printed too,
#                                        and whether it FITS the checkout as it is now
#   retro.sh prove RUN CHECKOUT PATCH COMMIT... -- COMMAND [ARG...]
#                                        for each commit: copy it, apply the patch, run the command, print the
#                                        commit, the last 40 lines and EXIT <code>, <n> s, and remove the copy.
#                                        A part of the patch that does not fit the old code is named and left out
#   retro.sh clean RUN                   remove the copies; proposals and patches stay
#
# The state of a run is `finished`, `going: <unit> <status>, ...`, `not started` (never approved) or
# `cancelled`. A run belongs to a repository when a commit that it worked on is in there.
#
# Lines of `facts`, with parts separated by " | ":
#   RUN, SOURCE, PROFILE, SWITCHES, NOTES and TIME, which is the time from the approval to the last change
#   UNIT      id, status, stage, rounds, fix lists, minutes, what was counted as an error, title
#   HEADS     id, then each commit it stood at, with the stage that came first there: a review's findings are
#             about the commit before its own line, and the next commit holds the repair
#   FAILED    id, stage, result, commit, minutes
#   UNSTEADY  id, stage: failed and then passed on the same commit
#   NOTE      id, stage: a remark in a line that passed
#   PARKED    id, stage, kind, reason, options, recommendation, answer
#   DECISION  id or "run", question, choice, reason
#   LATER     id, a follow-up
#   TASK      id/list, a task of a fix list or plan that failed
#   FINDING   number, id, report, severity, verdict, origin, place, problem, status. One that several rounds
#             report is there several times
#   UNREAD    a report whose findings are not in a table with a "verdict" column: read it
#   STAGE     stage, runs, failures, minutes in all, the longest with its unit. Waiting is part of the time
#   FILES     a folder of the run, the files in it
#   TOTAL     counts; a run with "nothing went wrong" has no finding, failure, park, error or decision
#
# Exit: 0, or for `try` that of the command. 1: the patch does not fit the checkout. 2: wrong call.
set -u
export GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1

die() { echo "retro: $*" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)

# awk functions: the cells of a table row, and an ISO time as minutes
# shellcheck disable=SC2016
lib='
function cells(line, c,   n, i) {
  sub(/\r$/, "", line); gsub(/\\[|]/, "\001", line); sub(/^[ \t]*[|]/, "", line); sub(/[|][ \t]*$/, "", line)
  n = split(line, c, "|")
  for (i = 1; i <= n; i++) { gsub("\001", "|", c[i]); c[i] = trim(c[i]) }
  return n
}
function trim(s) { gsub(/^[ \t]+|[ \t\r]+$/, "", s); return s }
function cut(s, n) { return length(s) > n ? substr(s, 1, n) "..." : s }
function join(c, from, to,   s) { for (s = c[from++]; from <= to; from++) s = s " | " c[from]; return s }
function minutes(t,   d, y, m) {
  if (t !~ /^2[0-9]+-/ || split(t, d, /[-T:Z]/) < 6) return -1
  y = d[1] + 0; m = d[2] + 0; if (m < 3) { y--; m += 12 }
  return (365 * y + int(y / 4) - int(y / 100) + int(y / 400) + int((153 * (m - 3) + 2) / 5) + d[3]) * 1440 + d[4] * 60 + d[5] + d[6] / 60
}
function since(a, b) { return a < 0 || b < a ? 0 : b - a }
'

# The rows of the unit table: id, stage, status, round, retries, last error, updated; separated by tabs
rows() {
  awk "$lib"'
    /^```/ { fence = !fence }
    fence || !/^[|]/ { if (on && !/^[|]/) exit; next }
    { n = cells($0, c) }
    !on { for (i = 1; i <= n; i++) at[c[i]] = i; if (("Unit" in at) && ("Status" in at)) { on = 1; wide = n } else split("", at); next }
    c[1] ~ /^:?-+:?$/ || c[1] == "" { next }
    { # A bar inside the last error moves what comes after it.
      print c[at["Unit"]] "\t" c[at["Stage"]] "\t" c[at["Status"]] "\t" c[at["Round"]] "\t" c[at["Retries"]] "\t" \
        join(c, at["Last error"], at["Last error"] + n - wide) "\t" c[n]
    }' "$1/.loop-state.md"
}
state_of() { # -> state, number of units, last change; separated by tabs
  rows "$1" | awk -F '\t' -v approved="$(sed -n 's/^Approved at: *//p' "$1/.loop-state.md" | head -n 1)" \
    -v answer="$(sed -n 's/^Q2: *//p' "$1/.loop-state.md" | tail -n 1 | tr -d '\r')" '
    { n++; if ($7 > last) last = $7 }
    $3 !~ /^(SHIPPED|MERGED|PARKED|ERROR|SKIPPED)$/ || $2 ~ /waits:/ {
      going = going (going == "" ? "" : ", ") $1 " " $3; if (match($2, /waits:.*/)) going = going " (" substr($2, RSTART) ")"
    }
    END {
      state = answer ~ /^Cancel/ ? "cancelled" : answer != "Approve" || approved !~ /^[0-9]/ || !n ? "not started" : \
        going != "" ? "going: " going : "finished"
      print state "\t" n + 0 "\t" (last == "" ? "-" : last)
    }'
}
is_run() { [ -f "$1/.loop-state.md" ] || die "no .loop-state.md in $1"; }

copy_of() { # run, checkout, commit or nothing -> sets copy
  local run top what made n=1 installed
  is_run "$1"; run=$(cd "$1" && pwd)
  top=$(git -C "$2" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $2"
  if [ -n "${3-}" ]; then
    what=$(git -C "$top" rev-parse --verify --quiet --end-of-options "$3^{commit}") || die "no such commit: $3"
  else
    what=$("$here/freeze-change.sh" --dir "$top" --fingerprint) || exit 2
    what=${what#* }
  fi
  mkdir -p "$run/retro" || exit 2
  made=$(TMPDIR=$run/retro "$here/git-read.sh" "$top" copy "$what") || exit 2
  while ! mkdir "$run/retro/copy-$n" 2>/dev/null; do n=$((n + 1)); [ "$n" -lt 1000 ] || die "cannot write to $run/retro"; done
  copy=$run/retro/copy-$n
  rmdir "$copy" && mv -- "$made" "$copy" || exit 2
  # A repository of its own, so that a check that asks git works, and the edits can be told from the rest.
  {
    git init -q --template= "$copy" && git -C "$copy" config retro.checkout "$top" && mkdir -p "$copy/.git/info" &&
      git -C "$copy" -c core.autocrlf=false -c core.safecrlf=false add -A -f &&
      git -C "$copy" -c core.hooksPath=/dev/null -c commit.gpgsign=false -c user.name=copy -c user.email=copy@example.invalid \
        commit -q --allow-empty -m "${3:-the files as they are now}"
  } >&2 || die "cannot make $copy a repository"
  printf '%s\n' __pycache__ .pytest_cache .mypy_cache .ruff_cache > "$copy/.git/info/exclude"
  # What was installed is not part of a copy. The tools of the checkout serve here too.
  for installed in node_modules .venv venv; do
    if [ -d "$top/$installed" ] && [ ! -e "$copy/$installed" ]; then
      ln -s "$top/$installed" "$copy/$installed"; echo "$installed" >> "$copy/.git/info/exclude"
    fi
  done
}
checkout_of() { git config --file "$1/.git/config" retro.checkout 2> /dev/null; } # fails for a folder that is no copy
run_in() { # copy, command -> its exit code
  local code
  cd -- "$1" || exit 2
  shift; SECONDS=0
  PYTHONDONTWRITEBYTECODE=1 "$@" < /dev/null; code=$?
  echo "EXIT $code, $SECONDS s"
  return "$code"
}

command=${1-}; [ $# -gt 0 ] && shift
# Only where text is cut up: a command in a copy runs in the user's own language settings.
case $command in runs | facts) export LC_ALL=C ;; esac
case $command in
runs)
  [ $# -le 1 ] || die "usage: runs [CHECKOUT]"
  top=$(git -C "${1:-.}" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: ${1:-.}"
  for run in "${HOME:?}"/.local/state/sergios-tech/loops/*/; do
    run=${run%/}; [ -f "$run/.loop-state.md" ] || continue
    cat "$run"/*/STATE.md 2>/dev/null | sed -nE 's/.*Head:? ([0-9a-f]{7,40})([^0-9a-f].*)?$/\1/p' | sort -u |
      git -C "$top" cat-file --batch-check 2>/dev/null | grep ' commit ' > /dev/null || continue
    state_of "$run" | awk -F '\t' -v run="$run" '{ print $3 "\tRUN " run " | " $1 " | " $2 " units | " $3 }'
  done | sort -r | cut -f 2-
  ;;

facts)
  [ $# -eq 1 ] || die "usage: facts RUN"
  is_run "$1"; run=$(cd "$1" && pwd)
  state=$(state_of "$run" | cut -f 1); echo "RUN $run | $state"
  sed -nE '/^[|]/q; s/^Source: */SOURCE /p; s/^Profile: */PROFILE /p; s/^Switches: */SWITCHES /p; s/^Notes: */NOTES /p' "$run/.loop-state.md"
  units=() states=() reports=() lists=()
  while IFS=$'\t' read -r id _; do
    case $id in */* | .*) continue ;; esac
    units+=("$id")
    [ ! -f "$run/$id/STATE.md" ] || states+=("$run/$id/STATE.md")
    for file in "$run/$id"/review-*.md; do [ ! -f "$file" ] || reports+=("$file"); done
    for file in "$run/$id"/*/.tasks-state.md; do [ ! -f "$file" ] || lists+=("$file"); done
  done <<EOT
$(rows "$run")
EOT
  # /dev/null stands in for a group that is empty: awk would wait for input without a file.
  {
    rows "$run" | sed 's/^/ROW	/'
    for id in ${units[@]+"${units[@]}"}; do
      fixes=0; for file in "$run/$id"/fix-*/; do [ ! -d "$file" ] || fixes=$((fixes + 1)); done
      printf 'FIXES\t%s\t%s\n' "$id" "$fixes"
    done
    [ ! -f "$run/UNITS.md" ] || sed -nE 's/^## ([^: ]+): *(.*)/TITLE	\1	\2/p' "$run/UNITS.md"
    awk "$lib"'
      function finish(   k) { if (unit != "") { print "SPAN\t" unit "\t" since(first, before); if (heads != "") print "OUT\tHEADS " unit heads; ask() } heads = "" }
      function ask() { if (kind != "") print "OUT\tPARKED " unit " | " stage " | " kind; kind = "" }
      FNR == 1 {
        finish(); unit = FILENAME; sub(/\/STATE\.md$/, "", unit); sub(/.*\//, "", unit)
        section = stage = head = ""; first = before = -1
      }
      /^## / { section = trim(substr($0, 4)); next }
      section == "" && /^Stage: / { stage = trim(substr($0, 8)) }
      section == "Evidence" && /^- / {
        n = split(substr($0, 3), p, / [|] /); at = minutes(p[n]); sha = p[n - 1]; sub(/^Head /, "", sha)
        text = n > 4 ? join(p, 3, n - 2) : p[3]; took = since(before, at); if (at >= 0) { if (first < 0) first = at; before = at }
        if (substr(sha, 1, 7) != head) { head = substr(sha, 1, 7); heads = heads " | " p[1] " " head }
        if (text ~ /^carried:/) next
        print "RUNS\t" p[1] "\t" unit "\t" p[2] "\t" took
        if (p[2] == "FAIL") { bad[unit, p[1], head] = 1; printf "OUT\tFAILED %s | %s | %s | %s | %.0f min\n", unit, p[1], cut(text, 500), head, took }
        else {
          if (p[1] ~ /^[245] / && bad[unit, p[1], head]) print "OUT\tUNSTEADY " unit " | " p[1] " | failed, then passed on " head
          if (text ~ /ci-retry/) print "OUT\tUNSTEADY " unit " | " p[1] " | " cut(text, 500)
          if (match(text, /NOTE |VERIFY SKIPPED/)) print "OUT\tNOTE " unit " | " p[1] " | " cut(substr(text, RSTART), 500)
        }
      }
      section == "Decisions" && /^[|]/ { n = cells($0, c); if (n > 4 && c[1] ~ /^[0-9]+$/) print "OUT\tDECISION " unit " | " c[2] " | " c[n - 1] " | " c[n] }
      section == "Follow-ups" && /^- / { print "OUT\tLATER " unit " | " trim(substr($0, 3)) }
      section == "Question" && NF { kind = kind (kind == "" || !/^[A-Z][a-z]+:/ ? "" : " |") " " trim($0); sub(/^ (Kind: *)?/, "", kind) }
      END { finish() }' ${states[@]+"${states[@]}"} /dev/null
    awk "$lib"'
      /^## Decisions/ { on = 1; next }
      /^## / { on = 0 }
      on && /^[|]/ { n = cells($0, c); if (n > 4 && c[1] ~ /^[0-9]+$/) print "OUT\tDECISION run | " c[2] " | " c[n - 1] " | " c[n] }' "$run/.loop-state.md"
    awk "$lib"'
      FNR == 1 { list = FILENAME; sub(/\/\.tasks-state\.md$/, "", list); unit = list; sub(/\/[^\/]*$/, "", unit); sub(/.*\//, "", unit); sub(/.*\//, "", list) }
      /^- [0-9]+ ERROR/ { print "OUT\tTASK " unit "/" list " | " trim(substr($0, 3)) }' ${lists[@]+"${lists[@]}"} /dev/null
    awk "$lib"'
      function finish() { if (report != "" && !found && last !~ /REVIEW (PASS|SKIPPED)/) print "OUT\tUNREAD " report " | " cut(last, 200) }
      FNR == 1 { finish(); report = FILENAME; unit = report; sub(/\/[^\/]*$/, "", unit); sub(/.*\//, "", unit); name = report; sub(/.*\//, "", name); sub(/\.md$/, "", name); found = wide = 0; last = "" }
      NF { last = trim($0) }
      !/^[ \t]*[|]/ { wide = 0; next }
      { n = cells($0, c) }
      !wide { split("", at); for (i = 1; i <= n; i++) at[tolower(c[i])] = i; if ("verdict" in at) wide = n; next }
      c[1] ~ /^:?-+:?$/ { next }
      { # A bar inside the problem moves what comes after it.
        found = 1; more = n > wide ? n - wide : 0; place = c[at["file:line"]]; gsub(/`/, "", place)
        for (key in at) if (key ~ /^problem/) problem = at[key]
        print "FINDING\t" unit " " name " | " c[at["severity"]] " " c[at["verdict"]] " | " c[at["origin"]] " | " place " | " \
          cut(problem ? join(c, problem, problem + more) : join(c, 1, n), 500) " | " c[at["status"] + more]
      }
      END { finish() }' ${reports[@]+"${reports[@]}"} /dev/null
    (cd "$run" && find . \( -name wt -o -name locks -o -name retro -o -name node_modules \) -prune -o -type f -print) | sort | awk '
      { folder = name = $0; sub(/^\.\//, "", folder); if (!sub(/\/[^\/]*$/, "", folder)) folder = "."; sub(/.*\//, "", name) }
      !(folder in names) { order[++n] = folder }
      { names[folder] = names[folder] (names[folder] == "" ? " | " : ", ") name }
      END { for (i = 1; i <= n; i++) print "LAST\tFILES " order[i] names[order[i]] }'
    printf 'APPROVED\t%s\n' "$(sed -n 's/^Approved at: *//p' "$run/.loop-state.md" | head -n 1)"
  } | awk -F '\t' -v state="$state" "$lib"'
    $1 == "ROW" { id[++units] = $2; stage[$2] = $3; status[$2] = $4; round[$2] = $5; retries[$2] = $6; error[$2] = $7; if ($8 > last) last = $8; next }
    $1 == "FIXES" { fixes[$2] = $3; next }
    $1 == "TITLE" { title[$2] = $3; next }
    $1 == "SPAN" { span[$2] = $3; next }
    $1 == "APPROVED" { approved = $2; next }
    $1 == "RUNS" {
      if (!($2 in runs)) order[++stages] = $2
      runs[$2]++; failed[$2] += $4 == "FAIL"; time[$2] += $5; if ($5 >= most[$2]) { most[$2] = $5; who[$2] = $3 }
      next
    }
    $1 == "FINDING" { sub(/^FINDING\t/, ""); out[++lines] = "FINDING " ++findings " | " $0; next }
    $1 == "LAST" { files[++folders] = $2; next }
    { sub(/^OUT\t/, ""); out[++lines] = $0; word = $0; sub(/ .*/, "", word); count[word]++ }
    END {
      printf "TIME %s to %s, %.0f min\n", approved, last, since(minutes(approved), minutes(last))
      for (i = 1; i <= units; i++) {
        u = id[i]; r = retries[u]; k = split(r, part, /, */); r = ""
        for (j = 1; j <= k; j++) if (part[j] ~ / [1-9][0-9]*\//) r = r (r == "" ? "" : ", ") part[j]
        if (r != "" || status[u] == "ERROR") { errors++; if (error[u] != "" && error[u] != "none") r = r (r == "" ? "" : ": ") error[u] }
        rounds += round[u]; again += round[u] > 1 ? round[u] - 1 : 0; parked += status[u] == "PARKED"
        printf "UNIT %s | %s | %s | %d rounds | %d fix lists | %.0f min | %s | %s\n", u, status[u], stage[u], round[u], fixes[u], span[u], (r == "" ? "no error" : r), title[u]
      }
      for (i = 1; i <= lines; i++) print out[i]
      for (i = 1; i <= stages; i++) { s = order[i]; printf "STAGE %s | %d runs | %d failed | %.0f min | longest %.0f min in %s\n", s, runs[s], failed[s], time[s], most[s], who[s] }
      for (i = 1; i <= folders; i++) print files[i]
      clean = state == "finished" && !(findings + again + parked + errors + count["FAILED"] + count["UNSTEADY"] + count["DECISION"] + count["TASK"] + count["UNREAD"])
      printf "TOTAL %d units, %d parked, %d with errors, %d review rounds, %d of them repeats, %d findings, %d failed stages, %d decisions%s\n", \
        units, parked, errors, rounds, again, findings, count["FAILED"], count["DECISION"], clean ? ": nothing went wrong" : ""
    }'
  ;;

copy)
  [ $# -eq 2 ] || [ $# -eq 3 ] || die "usage: copy RUN CHECKOUT [COMMIT]"
  copy_of "$@"
  echo "$copy"
  ;;

try)
  [ $# -ge 2 ] || die "usage: try COPY COMMAND [ARG...]"
  checkout_of "$1" > /dev/null || die "not a copy made by this script: $1"
  run_in "$@"
  ;;

prove)
  [ $# -ge 6 ] || die "usage: prove RUN CHECKOUT PATCH COMMIT... -- COMMAND [ARG...]"
  run=$1 checkout=$2 patch=$(cd "$(dirname "$3")" 2>/dev/null && pwd)/${3##*/}
  [ -f "$patch" ] || die "no such patch: $3"
  shift 3; commits=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do commits+=("$1"); shift; done
  [ $# -gt 1 ] && [ ${#commits[@]} -gt 0 ] || die "usage: prove RUN CHECKOUT PATCH COMMIT... -- COMMAND [ARG...]"
  shift
  for commit in "${commits[@]}"; do
    copy_of "$run" "$checkout" "$commit"
    echo "COMMIT $commit"
    if ! git -C "$copy" apply "$patch" 2> /dev/null; then
      git -C "$copy" apply --reject "$patch" 2>&1 | sed -n '/^error: while searching/d; s/^error: /DOES NOT FIT: /p'
      find "$copy" -name .git -prune -o -name '*.rej' -type f -exec rm -f {} +
    fi
    (run_in "$copy" "$@") 2>&1 | tail -n 40
    rm -rf -- "$copy"
  done
  ;;

patch)
  [ $# -eq 2 ] || die "usage: patch COPY NUMBER"
  case $2 in *[!0-9]* | '') die "not a number: $2" ;; esac
  top=$(checkout_of "$1") || die "not a copy made by this script: $1"
  copy=$(cd "$1" && pwd) && patch=${copy%/*}/$2.patch
  git -C "$copy" -c core.autocrlf=false -c core.safecrlf=false add -A || exit 2
  git -C "$copy" diff --cached --binary --no-color --no-ext-diff --no-textconv --src-prefix=a/ --dst-prefix=b/ HEAD > "$patch" || exit 2
  [ -s "$patch" ] || die "nothing was edited in $copy"
  cat "$patch"
  if git -C "$top" apply --check "$patch"; then echo "FITS $top: $patch"; else echo "DOES NOT FIT $top: $patch"; exit 1; fi
  ;;

clean)
  [ $# -eq 1 ] || die "usage: clean RUN"
  is_run "$1"
  for copy in "$1"/retro/copy-*/; do
    copy=${copy%/}
    if [ ! -L "$copy" ] && checkout_of "$copy" > /dev/null; then rm -rf -- "$copy" && echo "REMOVED $copy"; fi
  done
  ;;

*) die "unknown command: ${command:-none}. The header of this script lists them" ;;
esac
