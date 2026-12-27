#!/usr/bin/env bash
# Checks a task list before it is handed over or run.
#   check-tasks.sh <TASKS.md>
#
# A task is a line "- [ ] <number>. <title>" at the start of a line, with its fields indented below:
# "Verify:" or "Done when:", and optionally "Depends:" and "Covers:". A "## Coverage" table has the
# columns id, demand and tasks; the tasks of a demand that waits for an answer are "blocked", and
# "## Blocked on you" says why. A list without a task is sound only when something is blocked.
#
# Prints one line per problem, then a summary. Exit 0: the list is sound. 1: it has problems.
# 2: it could not be read.
set -u
export LC_ALL=C

[ $# -eq 1 ] || { echo "usage: check-tasks.sh <TASKS.md>" >&2; exit 2; }
[ -f "$1" ] && [ -r "$1" ] || { echo "cannot read $1" >&2; exit 2; }

awk '
function problem(text) { print "PROBLEM " text; problems++ }
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
# Splits "1, 4" or "AC-1, AC-2" and drops markup around the items.
function items(s, into,   n, i, parts, k) {
  gsub(/[`*]/, "", s); sub(/\.[ \t]*$/, "", s)
  n = split(s, parts, /[ \t]*,[ \t]*/); k = 0
  for (i = 1; i <= n; i++) { parts[i] = trim(parts[i]); if (parts[i] != "") into[++k] = parts[i] }
  return k
}
function field(line, name) {  # the text after "Name:", or "" when it is empty or the line is another field
  sub(/^[ \t]+([-*][ \t]+)?/, "", line); gsub(/\*\*/, "", line)
  return index(line, name ":") == 1 ? trim(substr(line, length(name) + 2)) : ""
}

{ sub(/\r$/, "") }
/^[ \t]*```/ { fence = !fence; next }
fence { next }
/^## / { section = tolower(trim(substr($0, 4))); task = 0; next }

/^- \[[ xX]\] / {
  rest = substr($0, 7)
  if (rest !~ /^[0-9]+\. *[^ ]/) { problem("line " NR ": a task needs a number and a title"); task = 0; next }
  task = rest; sub(/\..*/, "", task); task += 0
  if (task in line_of) problem("task " task ": the number is used twice")
  else if (count && task < last) problem("task " task ": comes after task " last)
  line_of[task] = NR; order[++count] = task; last = task
  open[task] = ($0 ~ /^- \[ \]/)
  if (rest ~ /\[small\]/ && rest ~ /\[(hard|approval)\]/) problem("task " task ": [small] does not go with [hard] or [approval]")
  next
}
/^[^ \t]/ && !/^\|/ { task = 0 }

task && /^[ \t]/ {
  if (field($0, "Verify") != "" || field($0, "Done when") != "") proof[task] = 1
  if ((value = field($0, "Depends")) != "" && tolower(value) !~ /^none/) {
    n = items(value, list)
    for (i = 1; i <= n; i++) needs[task, ++needed[task]] = list[i]
  }
  if ((value = field($0, "Covers")) != "") {
    n = items(value, list)
    for (i = 1; i <= n; i++) { covers[task, list[i]] = 1; claim[++claims] = task SUBSEP list[i] }
  }
}

section == "blocked on you" && /^[-*] / && tolower($0) !~ /^[-*] none/ { blocked++ }

section == "coverage" && /^\|/ {
  n = split($0, cell, "|")
  id = trim(cell[2]); gsub(/[`*]/, "", id)
  if (id ~ /^:?-+:?$/) { body = 1; next }
  if (!body) next
  rows++
  if (tolower(trim(cell[n - 1])) == "blocked") { waiting++; next }
  if ((n = items(cell[n - 1], list)) == 0 || list[1] !~ /^[0-9]+$/) { problem("coverage: " id " has no task"); next }
  for (i = 1; i <= n; i++) { table_id[++pairs] = id; table_task[pairs] = list[i] }
}

END {
  if (!count && !blocked) problem("no tasks: none of the lines starts with \"- [ ] <number>. <title>\"")
  for (i = 1; i <= count; i++) {
    t = order[i]
    if (open[t]) opened++
    if (open[t] && !proof[t]) problem("task " t ": has neither Verify nor Done when")
    for (j = 1; j <= needed[t]; j++) {
      d = needs[t, j]
      if (d !~ /^[0-9]+$/ || !((d + 0) in line_of)) problem("task " t ": depends on " d ", which is not in the list")
      else if (d + 0 >= t) problem("task " t ": depends on " d ", which does not come before it")
    }
  }
  for (i = 1; i <= pairs; i++) {
    t = table_task[i]
    if (!((t + 0) in line_of)) problem("coverage: " table_id[i] " names task " t ", which is not in the list")
    else if (!((t + 0, table_id[i]) in covers)) problem("task " t ": the table says it covers " table_id[i] ", its Covers line does not")
    in_table[t + 0, table_id[i]] = 1
  }
  if (waiting && !blocked) problem("coverage: a demand is blocked, but \"Blocked on you\" lists nothing")
  for (i = 1; i <= claims; i++) {
    split(claim[i], c, SUBSEP)
    if (!((c[1], c[2]) in in_table)) problem("task " c[1] ": covers " c[2] ", which the coverage table does not show")
  }
  printf "%d tasks (%d open), %d blocked, %d demands (%d without a task yet), %d problems\n", count, opened, blocked, rows, waiting, problems
  exit problems ? 1 : 0
}
' "$1"
