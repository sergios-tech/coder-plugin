#!/usr/bin/env bash
# Checks a ticket before it is handed over.
#   check-ticket.sh [--type story|task|bug] [--blocks "<name>|<name>|..."] <file>
#
# The first line that is not empty is the title, "# <title>" in Markdown. The blocks follow, each below its
# name: "## Scope", "**Scope**", or "Scope" on a line of its own in a text without markup. Without --type,
# the type follows from the blocks. --blocks names the blocks of a project's own template, in their order.
# They take the place of ours, and our rules for the text of a single block are then left out.
#
# Prints "PROBLEM ..." for each problem and "WARN ..." for each doubt, then a summary. Exit 0: no problem,
# perhaps doubts. 1: it has problems. 2: wrong call, or the file could not be read.
set -u
export LC_ALL=C

usage() { echo 'usage: check-ticket.sh [--type story|task|bug] [--blocks "<name>|<name>|..."] <file>' >&2; exit 2; }

type='' blocks='' file=''
while [ $# -gt 0 ]; do
  case "$1" in
    --type) case "${2-}" in story | task | bug) type=$2 ;; *) usage ;; esac; shift 2 ;;
    --blocks) [ -n "${2-}" ] || usage; blocks=$2; shift 2 ;;
    -*) usage ;;
    *) [ -z "$file" ] && [ -n "$1" ] || usage; file=$1; shift ;;
  esac
done
[ -n "$file" ] || usage
[ -f "$file" ] && [ -r "$file" ] || { echo "cannot read $file" >&2; exit 2; }
case "$file" in /*) ;; *) file=./$file ;; esac  # awk takes "a=b" for an assignment

# Awks disagree about what a character is, so the title is counted here, by its bytes: all but the line end and
# those from 128 to 191, which continue a character.
size=$(awk '/[^ \t\r]/ { gsub(/^[ \t]*(#+[ \t]+)?|[ \t\r]+$/, ""); print; exit }' "$file" | od -An -tu1 |
  awk '{ for (i = 1; i <= NF; i++) if ($i != 10 && ($i < 128 || $i > 191)) n++ } END { print n + 0 }')

OWN_BLOCKS=$blocks awk -v type="$type" -v size="$size" '
function problem(text) { print "PROBLEM " text; problems++ }
function warn(text) { print "WARN " text; warnings++ }
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function short(s) { s = trim(s); return length(s) > 60 ? substr(s, 1, 57) "..." : s }
function indent(s,   t) { t = s; sub(/^[ \t]+/, "", t); return length(s) - length(t) }
function is_item(s) { return s ~ /^[ \t]*([-*+]|[0-9]+[.)])([ \t]|$)/ }
function text_of(s) {  # a line without its bullet, its box and the marks for bold
  if (is_item(s)) { sub(/^[ \t]*([-*+]|[0-9]+[.)])[ \t]*/, "", s); sub(/^\[[ xX]?\]/, "", s) }
  gsub(/\*\*|__/, "", s); return trim(s)
}
function is_none(s) { s = tolower(text_of(s)); sub(/\.$/, "", s); return s == "none" || s == "not applicable" }
function is_label(s) { return text_of(s) ~ /:$/ }
function without_code(s) { gsub(/`[^`]*`/, " ", s); return s }
function block_name(s) {  # "## Scope:" and "**Scope**" -> "scope"
  s = trim(s); sub(/^#+[ \t]+/, "", s); sub(/[ \t]+#+$/, "", s); gsub(/\*/, "", s); sub(/:[ \t]*$/, "", s)
  return tolower(trim(s))
}
function phrase(text, list,   n, i, p) {  # the first of "a|b c" that the text holds as whole words
  text = tolower(text); gsub(/[^a-z0-9\200-\377-]+/, " ", text); text = " " text " "
  n = split(list, p, "|")
  for (i = 1; i <= n; i++) if (index(text, " " p[i] " ")) return p[i]
  return ""
}
function pairs(first, second,   n, m, i, j, a, b, all) {  # "a|b", "c|d" -> "a c|a d|b c|b d|"
  n = split(first, a, "|"); m = split(second, b, "|")
  for (i = 1; i <= n; i++) for (j = 1; j <= m; j++) all = all a[i] " " b[j] "|"
  return all
}
function take(names,   n, i, p) {  # sets the blocks that this ticket needs
  n = split(names, p, "|"); wanted = 0
  for (i = 1; i <= n; i++) if (trim(p[i]) != "") {
    want[++wanted] = trim(p[i]); place[block_name(p[i])] = wanted
    if (block_name(p[i]) ~ /^acceptance criteria/) criteria_block = wanted
  }
}
function is_heading(s) {  # in the style of this ticket
  if (style == "#") return s ~ /^#+[ \t]/
  return (block_name(s) in known) && (style == "" || s ~ /^[ \t]*\*\*[^*]+\*\*:?[ \t]*$/)
}

# kind[i] is "text", "code" or "skip", and comments are taken out of the text.
function sort_lines(   i, s, rest, end, comment, fence, opened) {
  for (i = 1; i <= NR; i++) {
    s = line[i]; kind[i] = "text"
    if (fence != "") {
      kind[i] = "code"
      if (trim(s) ~ /^(`+|~+)$/ && index(trim(s), fence) == 1) { kind[i] = "skip"; fence = "" }
      continue
    }
    if (!comment && match(s, /^[ \t]*(```+|~~~+)/)) {
      fence = trim(substr(s, 1, RLENGTH)); kind[i] = "skip"; opened = i; continue
    }
    rest = s; s = ""
    while (rest != "") {
      if (comment) {
        if (!(end = index(rest, "-->"))) break
        rest = substr(rest, end + 3); comment = 0
      } else if (end = index(rest, "<!--")) {
        warn("line " i ": a comment, perhaps left over from the template")
        s = s substr(rest, 1, end - 1); rest = substr(rest, end + 4); comment = 1
      } else { s = s rest; rest = "" }
    }
    line[i] = s
    if (s !~ /[^ \t]/ || s ~ /^[ \t]*([-*_][ \t]*)([-*_][ \t]*)([-*_][ \t]*)+$/) kind[i] = "skip"
    else if (!start) start = i
  }
  if (fence != "") problem("line " opened ": the code block is never closed")
}

function check_title(   title, low, p, words) {
  title = line[start]
  if (!start || (block_name(title) in known)) {
    problem("no title: the first line reads \"# <title>\""); start = 0; return
  }
  if (style == "#" && title !~ /^#[ \t]/) problem("line " start ": the title is no heading; write \"# <title>\"")
  sub(/^[ \t]*#+[ \t]+/, "", title); title = trim(title); low = tolower(title)
  if (size > 80) problem("the title has " size " characters (at most 80)")
  if (title ~ /\.$/) problem("the title ends with a full stop")
  if (low ~ /^[[(]?(user story|story|task|bug)([])]|[ \t]*:|[ \t]+(-|\342\200[\223\224])[ \t])/ ||
      low ~ /[[(](story|task|bug)[])]$/)
    problem("the title names the type, which has a place of its own in a tracker")
  else if (type == "bug" && phrase(title, "bug") != "") warn("the title says \"bug\"; name the symptom")
  if (type == "bug" && (p = phrase(title, "does not work|doesn t work|not working|is broken")) != "")
    warn("the title says \"" p "\"; name what happens instead")
  if (split(title, words, /[ \t]+/) < 3) warn("the title has fewer than three words")
}

function begin_block(i,   name, level) {
  name = here = block_name(line[i]); level = 1
  if (style == "#") level = match(line[i], /[^#]/) - 1
  if (block && level > top && !(name in place)) { here = block_name(want[block]); return }  # inside a block
  end_label(); block = 0
  if (name in place) {
    top = level; block = place[name]
    if (block in at) problem("line " i ": the block \"" want[block] "\" is there twice")
    else if (block > last) last = block
    else if (!disorder++)
      problem("line " i ": \"" want[block] "\" comes after \"" want[last] "\"; the order is " order())
    if (!(block in at)) at[block] = i
  }
  else if (own == "" && (name in known)) problem("line " i ": a " type " has no block \"" short(name) "\"")
  else warn("line " i ": \"" short(name) "\" is no block of the template")
}
function order(   b, s) { for (b = 1; b <= wanted; b++) s = s (b > 1 ? ", " : "") want[b]; return s }
function end_label() {
  if (label) problem("line " label ": nothing follows \"" short(text_of(line[label])) "\"")
  label = 0
}

function read_line(i, s,   text, low, words) {
  text = text_of(s); low = tolower(text)
  if (text == "") { problem("line " i ": an empty list item"); return }
  # A label is followed by something deeper, by a list or by a sentence, not by the next label or item.
  if (label && (indent(s) > indent(line[label]) || (is_item(s) ? !is_item(line[label]) : !is_label(s)))) label = 0
  end_label()
  if (is_label(s)) label = i
  else { filled[block]++; if (is_none(s)) none[block]++ }

  sub(/^[a-z ]+:[ \t]*/, "", low)
  if (low ~ /^(todo|tbd|tbc|xxx+|\?\?+|\.\.\.+|\342\200\246)[.!?]?$/)
    problem("line " i ": \"" short(text) "\" is still to be filled in")
  else if (phrase(without_code(s), "tbd|tbc") != "") warn("line " i ": something is still to be filled in")
  low = tolower(text)
  opens += gsub(/open:/, "&", low); checks += gsub(/to verify:/, "&", low)
  if (low ~ /^(estimated )?effort:/) effort = 1
  if (low ~ /^severity:/) severity = 1

  if (here == "info") info = info "\n" low
  if (here == "steps to reproduce" && s ~ /^[ \t]*[0-9]+[.)]/) steps++
  if (block && block == criteria_block && !is_none(s)) {
    if (is_item(s) && (!criteria || indent(s) <= outer)) { where[++criteria] = i; outer = indent(s) }
    if (criteria) criterion[criteria] = criterion[criteria] " " text
  }
  sub(/\.$/, "", low)
  if (is_item(s) && split(low, words, /[ \t]+/) >= 4) {
    if ((low in said) && home[low] != block) warn("line " i ": says the same as line " said[low])
    else { said[low] = i; home[low] = block }
  }
}

function check_leftovers(i, s,   before, tag, word) {
  s = without_code(s)
  while (match(s, /<[A-Za-z][^<>]*>/)) {
    before = RSTART > 1 ? substr(s, RSTART - 1, 1) : " "
    tag = substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH)
    word = tolower(tag); sub(/[ \t]*\/$/, "", word)
    if (before ~ /[A-Za-z0-9_]/ || tag ~ /=|:\/\/|@/ || index(tags, "|" word "|")) continue  # code, HTML or a link
    if (word ~ /[ \t|]/) problem("line " i ": \"<" short(tag) ">\" is left over from the template")
    else warn("line " i ": \"<" tag ">\" may be left over from the template, unless it is code; that needs backticks")
  }
}

function check_criteria(   i, s, p) {
  if (!criteria_block) warn("the template has no block \"Acceptance criteria\"; say elsewhere when the work is done")
  if ((criteria_block in at) && !criteria) problem("no acceptance criterion: each one is a list item")
  for (i = 1; i <= criteria; i++) {
    s = without_code(criterion[i]); gsub(/"[^"]*"/, " ", s)
    if ((p = phrase(s, vague)) != "") problem("line " where[i] ": no test can prove \"" p "\" wrong")
    else if ((p = phrase(s, doubtful)) != "") warn("line " where[i] ": can a test prove \"" p "\" wrong?")
  }
}

function check_type(   b) {
  if (type == "story" && ((b = place["info"]) in at))
    if (info !~ /\nas an? / || info !~ /[\n ]i want / || info !~ /[\n ]so that /)
      problem("line " at[b] ": the info of a story reads \"As a ...\", \"I want ...\", \"So that ...\"")
  if (type == "bug" && filled[b = place["steps to reproduce"]] && !steps) {
    if (none[b] == filled[b]) warn("line " at[b] ": without steps nobody can reproduce the bug")
    else problem("line " at[b] ": the steps to reproduce are not numbered")
  }
  if (type != "story" && !effort) warn("no line \"Effort: ...\"")
  if (type == "bug" && !severity) warn("no line \"Severity: ...\"")
}

BEGIN {
  ours["story"] = "Info|Technical Notes|Acceptance Criteria"
  ours["task"] = "Info|Technical Details|Acceptance Criteria|Scope|Out of Scope|Authorization|Tests|Summary"
  ours["bug"] = "Info|Environment|Steps to Reproduce|Expected Result|Actual Result|" substr(ours["task"], 6)
  vague = pairs("works|work|working|behaves|behave|functions|function", \
      "correctly|properly|as expected|as intended|fine|well") \
    pairs("is|are|gets|becomes|must be|should be|will be", \
      "improved|better|faster|easier|easy|fast|intuitive|robust|good") \
    "easy to use|user-friendly|user friendly|and so on|etc"
  doubtful = "correctly|properly|as expected|as intended|appropriate|appropriately|as needed|if needed|if possible" \
    "|works as before|work as before|quickly|fast|better|improved|robust|reasonable|acceptable|sufficient" \
    "|several|various|some|many"
  tags = "|a|b|br|code|del|details|div|em|hr|i|img|kbd|li|ol|p|pre|s|span|strong|sub|summary|sup|table|td|th|tr|u|ul|"
}

{ sub(/\r$/, ""); line[NR] = $0 }

END {
  own = ENVIRON["OWN_BLOCKS"]
  if (own != "") take(own); else for (t in ours) take(ours[t])
  for (name in place) known[name] = 1
  sort_lines()
  for (i = start + 1; i <= NR; i++) if (kind[i] == "text" && (block_name(line[i]) in known)) {
    if (line[i] ~ /^#+[ \t]/) { style = "#"; break }
    if (line[i] ~ /^[ \t]*\*\*/) style = "*"
  }
  if (own == "") {
    for (i = start; type == "" && i <= NR; i++) if (i && kind[i] == "text" && is_heading(line[i])) {
      name = block_name(line[i])
      if (name ~ /^(environment|steps to reproduce|expected result|actual result)$/) type = "bug"
      else if (name == "technical notes") type = "story"
    }
    if (type == "") type = "task"
    split("", place); take(ours[type])
  }

  check_title()
  for (i = start + 1; i <= NR; i++) {
    if (kind[i] == "skip") continue
    # In a text without markup, output is what is indented by four spaces.
    if (kind[i] == "code" || (style == "" && line[i] ~ /^(\t|    )/ && !is_item(line[i]))) {
      kind[i] = "code"; filled[block]++; label = 0
    }
    else if (is_heading(line[i])) begin_block(i)
    else read_line(i, line[i])
  }
  end_label()
  for (b = 1; b <= wanted; b++) {
    if (!(b in at)) problem("the block \"" want[b] "\" is missing")
    else if (!filled[b]) problem("line " at[b] ": \"" want[b] "\" is empty; write \"None.\" or \"Not applicable.\"")
    else found++
  }
  for (i = 1; i <= NR; i++) if (kind[i] == "text") check_leftovers(i, line[i])
  check_criteria()
  if (own == "") check_type()

  printf "%s: %d of %d blocks, %d criteria, %d open, %d to verify, %d problems, %d warnings\n",
    (type == "" ? "ticket" : type), found, wanted, criteria, opens, checks, problems, warnings
  exit problems ? 1 : 0
}
' "$file"
