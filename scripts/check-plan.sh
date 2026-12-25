#!/usr/bin/env bash
# Checks a plan before it is handed over or run.
#   check-plan.sh <PLAN.md>
#
# A unit is a heading "## Unit <id>: <title>" with its fields below it, each at the start of a line:
# "Depends:", "Files:", "Delivers:", "Covers:" and "Done when:", and optionally "Decision:" and others.
# Below "Covers:" stands one line "- **<demand>** <its text>" for each demand. Everything about the whole
# plan comes before the first unit: "Source:", "Repository:", "## Open decisions" with items
# "- **D-1** ..." that have "Recommended:" and "Units:", "## Assumptions", and "## Coverage", a table
# whose last column names the units of each demand and the decision it waits for, such as "B (D-1)".
#
# Prints one line per problem, then a summary. Exit 0: the plan is sound. 1: it has problems.
# 2: it could not be read.
set -u
export LC_ALL=C

[ $# -eq 1 ] || { echo "usage: check-plan.sh <PLAN.md>" >&2; exit 2; }
[ -f "$1" ] && [ -r "$1" ] || { echo "cannot read $1" >&2; exit 2; }

awk '
function problem(text) { print "PROBLEM " text; problems++ }
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
# Splits "A, C" or "B (D-1)" into its ids and drops the markup around them.
function items(s, into,   n, i, parts, k) {
  gsub(/[`*]/, "", s); gsub(/[()]/, ",", s); sub(/\.[ \t]*$/, "", s)
  n = split(s, parts, ","); k = 0
  for (i = 1; i <= n; i++) { parts[i] = trim(parts[i]); if (parts[i] != "") into[++k] = parts[i] }
  return k
}
function field(line, name) {  # the text after "Name:", or "" when it is empty or the line is another field
  sub(/^[ \t]*[-*][ \t]+/, "", line); gsub(/\*\*/, "", line); line = trim(line)
  return index(line, name ":") == 1 ? trim(substr(line, length(name) + 2)) : ""
}
function first_id(line) {  # the id that opens an item, without its markup; the text after it goes to "after"
  sub(/^[-*][ \t]+/, "", line); gsub(/[`*]/, "", line); line = trim(line)
  after = line; sub(/^[^ \t:,]*[ \t:,.]*/, "", after)
  sub(/[ \t:,].*$/, "", line); sub(/\.$/, "", line)
  return line
}
function decided(line,   d) {  # notes each decision that a line of the unit names
  while (match(line, /D-[0-9]+/)) {
    d = substr(line, RSTART, RLENGTH); line = substr(line, RSTART + RLENGTH)
    if (!((unit, d) in taken)) { taken[unit, d] = 1; uses++; use_unit[uses] = unit; use_id[uses] = d }
  }
}

{ sub(/\r$/, "") }
/^[ \t]*```/ { fence = !fence; if (unit && label != "" && label != "Covers") has[unit, label] = 1; next }
fence { next }

/^## Unit([ \t:]|$)/ {
  id = $0; sub(/^## Unit[ \t]*/, "", id); label = ""; unit = 0; section = ""; started = 1
  if (id !~ /^[^ \t:]+[ \t]*:[ \t]*[^ \t]/) { problem("line " NR ": a unit heading reads \"## Unit <id>: <title>\""); next }
  sub(/[ \t]*:.*$/, "", id)
  if (id !~ /^[A-Za-z0-9][A-Za-z0-9._-]*$/ || id ~ /\.\./ || tolower(id) ~ /^(none|wt|locks)$/)
    problem("unit " id ": the id is no good as a folder name; take a letter or a number")
  if (tolower(id) in known) { problem("unit " id ": the id is used twice"); next }
  known[tolower(id)] = 1; number[id] = ++count; name[count] = id; unit = count
  next
}
/^#+[ \t]/ {
  if (started) problem("line " NR ": \"" $0 "\" is a heading after the first unit; only units have one there")
  unit = 0; section = started ? "" : tolower(trim(substr($0, 3))); decision = ""; body = 0
  next
}

!started && field($0, "Source") != "" { source = 1 }
!started && field($0, "Repository") != "" { repositories++ }

unit && /^(\*\*)?(Depends|Files|Repository|Delivers|Covers|Decision|Shared|Steps|Can.+t be undone|Done when):/ {
  label = $0; gsub(/\*\*/, "", label); sub(/:.*$/, "", label)
  if ((value = field($0, label)) == "") next
  has[unit, label] = 1
  if (label == "Depends" && tolower(value) !~ /^none/) {
    n = items(value, list)
    for (i = 1; i <= n; i++) needs[unit, ++needed[unit]] = list[i]
  }
  if (label == "Decision") decided(value)
  next
}
unit && label == "Covers" && /^[-*][ \t]/ {
  id = first_id($0); has[unit, label] = 1
  if (after == "") problem("unit " name[unit] ": covers " id " without its text")
  covers[unit, id] = 1; claims++; claim_unit[claims] = unit; claim_id[claims] = id
  next
}
unit && label != "" && label != "Covers" && /[^ \t]/ { has[unit, label] = 1; if (label == "Decision") decided($0) }

section == "assumptions" && /^[-*][ \t]/ && tolower($0) !~ /^[-*][ \t]+none/ { assumptions++ }

section == "open decisions" && /^[-*][ \t]/ && tolower($0) !~ /^[-*][ \t]+none/ {
  decision = first_id($0)
  if (decision !~ /^D-[0-9]+$/) problem("line " NR ": an open decision starts with \"- **D-1**\" and the like")
  else if (decision in open) problem("decision " decision ": the number is used twice")
  open[decision] = 1; decision_of[++decisions] = decision
  next
}
section == "open decisions" && decision != "" {
  if (field($0, "Recommended") != "") recommended[decision] = 1
  if ((value = field($0, "Units")) != "") {
    n = items(value, list)
    for (i = 1; i <= n; i++) { waits++; wait_id[waits] = decision; wait_unit[waits] = list[i] }
  }
}

section == "coverage" && /^\|/ {
  n = split($0, cell, "|")
  id = trim(cell[2]); gsub(/[`*]/, "", id)
  if (id ~ /^:?-+:?$/) { body = 1; next }
  if (!body) next
  rows++; in_rows[id] = 1
  if ((n = items(cell[n - 1], list)) == 0) problem("coverage: " id " has no unit")
  for (i = 1; i <= n; i++) { pairs++; table_id[pairs] = id; table_unit[pairs] = list[i] }
}

END {
  if (!count) problem("no units: no heading reads \"## Unit <id>: <title>\"")
  if (!source) problem("header: no \"Source:\" line before the first unit")
  if (!repositories) problem("header: no \"Repository:\" line before the first unit")
  if (!rows) problem("coverage: no table \"## Coverage\" before the first unit")

  split("Depends,Files,Delivers,Covers,Done when", required, ",")
  for (u = 1; u <= count; u++) {
    for (i = 1; i <= 5; i++) if (!((u, required[i]) in has)) problem("unit " name[u] ": has no " required[i])
    if (repositories > 1 && !((u, "Repository") in has)) problem("unit " name[u] ": does not say in which repository")
    left[u] = 1
    for (i = 1; i <= needed[u]; i++) {
      d = needs[u, i]
      if (d in number) on[u, number[d]] = 1
      else problem("unit " name[u] ": depends on " d ", which is not in the plan")
    }
  }
  # Take away the units that nothing holds back, then those that hold nothing back. What is left is in a cycle.
  do {
    changed = 0
    for (u = 1; u <= count; u++) if (left[u]) {
      before = after_it = 0
      for (v = 1; v <= count; v++) if (left[v]) { if ((u, v) in on) before = 1; if ((v, u) in on) after_it = 1 }
      if (!before || !after_it) { left[u] = 0; changed = 1 }
    }
  } while (changed)
  for (u = 1; u <= count; u++) if (left[u]) cycle = cycle (cycle == "" ? "" : ", ") name[u]
  if (cycle != "") problem("dependencies go in a circle: " cycle)

  for (i = 1; i <= pairs; i++) {
    x = table_unit[i]
    if (x in number) {
      if (!((number[x], table_id[i]) in covers)) problem("unit " x ": the table says it covers " table_id[i] ", its Covers does not")
      in_table[number[x], table_id[i]] = 1
    } else if (!(x in open)) problem("coverage: " table_id[i] " names " x ", which is neither a unit nor an open decision")
  }
  if (rows) for (i = 1; i <= claims; i++)
    if (!((claim_unit[i], claim_id[i]) in in_table)) problem("unit " name[claim_unit[i]] ": covers " claim_id[i] ", which the coverage table does not show")

  for (i = 1; i <= waits; i++) {
    x = wait_unit[i]; d = wait_id[i]; has_units[d] = 1; if (x in number) listed[number[x], d] = 1
    if (!(x in number)) problem("decision " d ": names unit " x ", which is not in the plan")
    else if (!((number[x], d) in taken)) problem("unit " x ": waits for " d ", but has no \"Decision:\" line for it")
  }
  for (i = 1; i <= decisions; i++) {
    d = decision_of[i]
    if (!(d in recommended)) problem("decision " d ": recommends nothing")
    if (!(d in has_units)) problem("decision " d ": names no units")
  }
  for (i = 1; i <= uses; i++)
    if (!((use_unit[i], use_id[i]) in listed)) problem("unit " name[use_unit[i]] ": names " use_id[i] ", which does not list this unit under \"Units:\"")

  printf "%d units, %d assumptions, %d open decisions, %d demands, %d problems\n", count, assumptions, decisions, rows, problems
  exit problems ? 1 : 0
}
' "$1"
