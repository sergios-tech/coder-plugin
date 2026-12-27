#!/usr/bin/env bash
# Keeps the books of an audit: what is in scope, who reads what, what they found, and the report.
#   audit-run.sh open [PATH... | --base REF | --all] [--topics LIST] [--min SEVERITY] [--top N]
#                     [--out FILE] [--dir CHECKOUT]
#                                  start an audit, or go on with the one of the same scope and code
#   audit-run.sh check RUN NAME     is the answer of this reader or checker complete?
#   audit-run.sh next RUN           what has to be done now
#   audit-run.sh report RUN         write RUN/report.md and print its summary
#
# Without PATH, --base or --all, the scope is the change that freeze-change.sh takes. PATHs are relative
# to the root of the repository or to CHECKOUT. RUN is a folder in
# ~/.local/state/sergios-tech/audits/<project>/<scope>/, named after the code it judges, so other code
# gets another folder. In it:
#   units/<r1, g1, x>.txt    a reader's topics and files (lines, path, note)
#   answers/<name>.md        what the reader found, written by the reader
#   merge.txt                which candidates are one finding: "1 = r1.2 r3.1" or "drop r2.4: why"
#   claims/<c1>.md           findings without their author, for one checker
#   verdicts/<c1>.md         what the checker says, written by the checker
#   notes.md, report.md      remarks for the report, and the report
# It reads the checkout and writes only to RUN. --out is only passed on: the caller copies the report.
# Exit 0: done. 1: an answer or merge.txt has problems. 2: wrong call or git error. 3: nothing in scope.
# shellcheck disable=SC2030,SC2031
set -u
export LC_ALL=C GIT_OPTIONAL_LOCKS=0

die() { echo "audit-run: $*" >&2; exit "${code:-2}"; }
slug() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-//; s/-$//' | cut -c 1-40; }
hash() { git hash-object --stdin | cut -c "1-$1"; }
fact() { sed -n "s/^$1=//p" "$run/run.txt"; }
commas() { sed 's/ /, /g'; }
here=$(cd "$(dirname "$0")" && pwd)
state=${HOME:?}/.local/state/sergios-tech/audits
every='correctness state performance security structure errors tests accessibility'
tmp=$(mktemp -d) || exit 2
trap 'rm -rf -- "$tmp"' EXIT

# ---- the scope

# Writes the tree of the working files to $1 (mode, hash, size, path), without reports of earlier audits.
list_tree() { # file, checkout, list of reports -> work
  local print
  print=$("$BASH" "$here/freeze-change.sh" --dir "$2" --fingerprint) || exit 2
  work=${print#* }
  git -C "$2" ls-tree -r -l -z --full-tree "$work" | tr '\0\n' '\n?' | awk -v reports="$3" '
    BEGIN { while ((getline line < reports) > 0) skip[line] = 1 }
    { tab = index($0, "\t"); split(substr($0, 1, tab - 1), f, " "); path = substr($0, tab + 1); gsub(/\t/, "?", path)
      if (!(path in skip)) print f[1] "\t" f[3] "\t" f[4] + 0 "\t" path }' > "$1"
}
changed_files() { # old tree, new tree -> how many files differ, and the first five
  awk -F '\t' 'NR == FNR { old[$4] = $1 $2; next }
    { if (old[$4] != $1 $2) differ($4); delete old[$4] }
    END { for (path in old) differ(path); print n " files changed: " names (n > 5 ? " ..." : "") }
    function differ(path) { if (++n <= 5) names = names (n > 1 ? ", " : "") path }' "$1" "$2"
}

# Sorts the files in scope into files.txt (lines, path, note) and skipped.txt (reason, path).
sort_files() {
  git --no-pager grep -z -c -I -e '' "$work" | tr '\0' '\t' | sed 's/^[^:]*://' > "$tmp/counts"
  git --no-pager grep -z -n -I -i -E -e '@generated|auto-?generated|automatically generated|generated.*do not (edit|modify)|do not (edit|modify).*generated' "$work" |
    tr '\0' '\t' | sed 's/^[^:]*://' | awk -F '\t' '$2 + 0 <= 10 { print $1 }' > "$tmp/made"
  awk -F '\t' -v tmp="$tmp" -v kind="$kind" '
    function lines_in(file,   line, n) { n = 0; while ((getline line < file) > 0) at[++n] = line; return n }
    function reason(path, mode, size, lines,   low, name) {
      if (mode == "160000") return "submodule"
      if (mode == "120000") return "link"
      if (!size) return "empty"
      if (!(path in count)) return "binary"
      if (path in wanted) return ""
      low = tolower(path); name = low; sub(/.*\//, "", name)
      if (low ~ /^vendor\/|(^|\/)(node_modules|bower_components|third[_-]party|\.yarn)\//) return "third-party"
      if (name ~ /(\.lock|-lock\.json|-lock\.yaml|\.lockb|\.lockfile|\.lock\.hcl)$|^(go\.sum|npm-shrinkwrap\.json|packages\.lock\.json)$/) return "lock file"
      if ((path in made) || name ~ /(\.min\.js|\.min\.css|\.map|\.snap|\.pb\.go|_pb2\.py|\.g\.dart|\.g\.cs|\.designer\.cs)$/) return "generated"
      if ((size > 20000 && size / lines > 400) || name ~ /\.(csv|tsv|svg|geojson|ndjson|jsonl|po)$/) return "data"
      if (lines > 1000 && name ~ /\.(json|xml|yaml|yml|txt)$/) return "data"
      if (name ~ /\.(md|markdown|rst|adoc)$/ || (name ~ /\.txt$/ && name !~ /^(requirements|constraints|cmakelists)/)) return "document"
      if (name ~ /^(license|licence|notice|copying|authors|codeowners)$/) return "document"
      return ""
    }
    BEGIN {
      n = lines_in(tmp "/counts"); for (i = 1; i <= n; i++) { split(at[i], f, "\t"); count[f[1]] = f[2] }
      n = lines_in(tmp "/made"); for (i = 1; i <= n; i++) made[at[i]] = 1
      paths = lines_in(tmp "/paths"); for (i = 1; i <= paths; i++) { path_of[i] = at[i]; wanted[at[i]] = 1 }
      if (kind == "change") {
        n = lines_in(tmp "/changed")
        for (i = 1; i <= n; i++) {
          letter = substr(at[i], 1, 1)
          if (letter == "D") gone[at[++i]] = 1
          else { if (letter == "R" || letter == "C") i++; changed[at[++i]] = 1 }
        }
        for (path in gone) print 0 "\t" path "\tdeleted" > (tmp "/files")
      }
    }
    {
      path = $4; mine = kind == "all" || (path in changed)
      for (i = 1; i <= paths && !mine; i++) mine = path_of[i] == "" || path == path_of[i] || index(path, path_of[i] "/") == 1
      lines = path in count ? count[path] : 0; why = reason(path, $1, $3, lines)
      if (why == "document" && tolower(path) !~ /licen[cs]e/) { depth = gsub(/\//, "/", path); print depth "\t" path > (tmp "/docs") }
      if (!mine) next
      if (why != "") { print why "\t" path > (tmp "/skipped"); next }
      weight = int($3 / 60); print (weight > lines ? weight : lines) "\t" path "\t-" > (tmp "/files")
    }' "$tmp/tree"
  touch "$tmp/files" "$tmp/skipped" "$tmp/docs"
}

# Divides files.txt into the lists of the readers. A test goes with what it tests, and a group ends
# where a folder does, if it can. A longer file is shared out by line ranges.
divide() { # plan -> units/*.txt
  local lane topic mine n=0 body=$tmp/body
  sort -t '	' -k 2 "$tmp/files" > "$new/files.txt"
  mkdir "$new/units"
  if [ "$1" != groups ]; then
    for lane in "correctness state errors" "security performance" "structure tests accessibility"; do
      if [ "$1" = one ]; then [ "$n" = 0 ] || break; lane=$topics; fi
      mine=''; for topic in $lane; do case " $topics " in *" $topic "*) mine="$mine $topic" ;; esac; done
      [ -n "$mine" ] || continue
      n=$((n + 1)); { echo "Topics:$mine"; cat "$new/files.txt"; } > "$new/units/r$n.txt"
    done
    return
  fi
  mine=''; for topic in $topics; do [ "$topic" = structure ] || mine="$mine $topic"; done
  awk -F '\t' '
    { path = $2; name = path; sub(/.*\//, "", name); dir = substr(path, 1, length(path) - length(name))
      stem = tolower(name); test = (tolower(dir) ~ /(^|\/)(tests?|specs?|__tests__|e2e)\// || stem ~ /^test_|[._-](test|spec)s?\./ || name ~ /Tests?\./)
      sub(/^(test|spec)_/, "", stem); sub(/\..*/, "", stem); if (test) sub(/[._-]?(tests?|specs?)$/, "", stem)
      if (stem == "") stem = name
      if (!test) { homes[stem]++; if (homes[stem] == 1 || home[stem] == dir) { home[stem] = dir; homes[stem] = 1 } }
      n++; lines[n] = $1; paths[n] = path; note[n] = $3; dirs[n] = dir; stems[n] = stem; tests[n] = test }
    END { for (i = 1; i <= n; i++) {
      d = tests[i] && homes[stems[i]] == 1 ? home[stems[i]] : dirs[i]
      print d "\t" stems[i] "\t" lines[i] "\t" paths[i] "\t" note[i] } }' "$new/files.txt" | sort > "$body"
  awk -F '\t' -v folder="$new/units/" -v topics="${mine:- structure}" -v most=15 -v long=3000 '
    function put(k, lines, note) { m++; in_group[m] = g; text[m] = lines "\t" path[k] "\t" note; files[g]++; sum[g] += lines }
    { n++; dir[n] = $1; key[n] = $1 "\t" $2; size[n] = $3; path[n] = $4; note[n] = $5 }
    END {
      for (i = 1; i <= n; i = j) { # files i to j - 1 belong together
        lines = 0
        for (j = i; j <= n && key[j] == key[i]; j++) if (size[j] <= long) lines += size[j]
        if (!g || files[g] + j - i > most || sum[g] + lines > long || (dir[i] != dir[i - 1] && (files[g] > most / 2 || sum[g] > long / 2))) g++
        for (k = i; k < j; k++) {
          if (size[k] <= long) { if (files[g] >= most) g++; put(k, size[k], note[k]); continue }
          for (from = 1; from <= size[k]; from += long) { # more than one reader can hold
            to = from + long - 1; if (to > size[k]) to = size[k]
            if (files[g]) g++
            put(k, to - from + 1, "lines " from "-" to) }
          if (k < n) g++
        }
      }
      for (i = 1; i <= g; i++) { # a few files that are left over go to the group before them
        if (!files[i]) continue
        if (last && files[i] + files[last] <= most + 3 && (files[i] < most / 3 || files[last] < most / 3) && sum[i] + sum[last] <= long) { files[last] += files[i]; sum[last] += sum[i] }
        else { last = i; number[i] = ++groups; print "Topics:" topics > (folder "g" groups ".txt") }
        goes_to[i] = last
      }
      for (i = 1; i <= m; i++) print text[i] > (folder "g" number[goes_to[in_group[i]]] ".txt")
    }' "$body"
  { case " $topics " in *' structure '*) echo "Topics: structure across-files" ;; *) echo "Topics: across-files" ;; esac; cat "$new/files.txt"; } > "$new/units/x.txt"
}

open_run() {
  local dir=. base='' topics='' asked='' min=low top=0 out='' label from='' base_ref='' path place bad plan news topic screens='' left='' rel scopes=0
  kind=change; : > "$tmp/paths"; : > "$tmp/given"
  while [ $# -gt 0 ]; do
    case $1 in
      --all) kind=all; shift; continue ;;
      --dir | --base | --topics | --min | --top | --out) [ $# -gt 1 ] && [ -n "$2" ] || die "$1 needs a value" ;;
      -*) die "unknown option $1" ;;
      *) printf '%s\n' "$1" >> "$tmp/given"; shift; continue ;;
    esac
    case $1 in
      --dir) dir=$2 ;; --base) base=$2 ;; --topics) asked=$2 ;; --min) min=$2 ;; --top) top=$2 ;; --out) out=$2 ;;
    esac
    shift 2
  done
  [ "$kind" = all ] && scopes=$((scopes + 1)); [ -n "$base" ] && scopes=$((scopes + 1)); [ -s "$tmp/given" ] && scopes=$((scopes + 1))
  [ "$scopes" -le 1 ] || die "use only one of a path, --base and --all"
  case $min in critical | high | medium | low) ;; *) die "unknown severity $min; there are critical, high, medium and low" ;; esac
  case $top in '' | *[!0-9]*) die "--top needs a number" ;; esac
  for topic in $(printf '%s' "$asked" | tr ',' ' '); do
    case " $every " in *" $topic "*) ;; *) die "unknown topic $topic; there are $(echo "$every" | commas)" ;; esac
  done
  for topic in $every; do case ",$(printf '%s' "$asked" | tr -d ' ')," in ,, | *",$topic,"*) topics="$topics $topic" ;; esac; done
  topics=${topics# }

  root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || die "not a git checkout: $dir"
  rel=$(git -C "$dir" rev-parse --show-prefix)
  cd -- "$root" || exit 2
  root=$PWD
  : > "$tmp/none"
  list_tree "$tmp/tree" "$root" "$tmp/none"
  if [ -s "$tmp/given" ]; then
    kind=paths
    while IFS= read -r path; do
      place=${path#"$root"}; [ "$place" = "$path" ] || place=${place#/}
      while [ "$place" != "${place#./}" ]; do place=${place#./}; done
      place=${place%/}; [ "$place" != . ] || place=${rel%/}
      bad=1
      for place in "$place" "$rel$place"; do
        if [ -z "$place" ] || P=$place awk -F '\t' '$4 == ENVIRON["P"] || index($4, ENVIRON["P"] "/") == 1 { found = 1; exit } END { exit !found }' "$tmp/tree"; then bad=''; break; fi
      done
      if [ -n "$bad" ]; then
        [ ! -e "$root/$path" ] || die "git knows no file in $path: it is empty or ignored"
        die "no such file or folder in the checkout: $path"
      fi
      printf '%s\n' "$place" >> "$tmp/paths"
    done < "$tmp/given"
    sort -u -o "$tmp/paths" "$tmp/paths"
    label=$(sed 's/^$/the whole project/' "$tmp/paths" | tr '\n' ' ' | sed 's/ $//' | commas)
  elif [ "$kind" = all ]; then label="the whole project"
  else
    if [ -n "$base" ]; then set -- --base "$base"; else set --; fi
    "$BASH" "$here/freeze-change.sh" --dir "$root" "$@" --out "$tmp/change" > "$tmp/said" 2>&1
    case $? in 0 | 3) ;; *) die "$(sed 's/^freeze-change: //' "$tmp/said")" ;; esac
    from=$(sed -n 's/^from=//p' "$tmp/change/scope.txt"); base_ref=$(sed -n 's/^base_ref=//p' "$tmp/change/scope.txt")
    label="the change since $base_ref"
    [ -s "$tmp/change/files.txt" ] || code=3 die "nothing changed since $base_ref; name a path or --all to audit code as it is"
    git diff --no-ext-diff -M --name-status -z "$from" "$work" | tr '\0\n' '\n?' > "$tmp/changed"
  fi

  project=$state/$(slug "${root##*/}")-$(printf '%s' "$root" | hash 6)
  scope=$project/$(slug "$label")-$(printf '%s\n' "$label" "$topics" "$asked" | hash 6)
  if [ -n "$out" ]; then
    case $out in /*) ;; *) out=$OLDPWD/$out ;; esac
    path=$out; bad=1
    while [ -e "$out" ] && ! head -n 1 "$out" 2>/dev/null | grep -q '^# Deep review of '; do
      bad=$((bad + 1)); rel=${path##*/}
      case $rel in ?*.*) out=${path%.*}-$bad.${rel##*.} ;; *) out=$path-$bad ;; esac
    done
  fi
  mkdir -p "$scope" || exit 2
  touch "$scope/reports"
  case $out in "$root"/*) grep -qxF "${out#"$root"/}" "$scope/reports" || printf '%s\n' "${out#"$root"/}" >> "$scope/reports" ;; esac
  list_tree "$tmp/tree" "$root" "$scope/reports"
  run=$scope/$({ cat "$tmp/tree"; echo "$from"; } | hash 12)

  news=resumed
  if [ ! -f "$run/run.txt" ]; then
    news=new
    # shellcheck disable=SC2012
    path=$(ls -t "$scope"/*/tree.txt 2>/dev/null | head -n 1)
    if [ -n "$path" ]; then
      news=$(changed_files "$path" "$tmp/tree")
      case $news in ' files'*) news="the base of the change moved" ;; esac
      news="started again, because the code differs from the last audit of this scope: $news"
    fi
    sort_files
    if [ ! -s "$tmp/files" ]; then
      code=3 die "nothing to audit in $label: it holds only $(cut -f 1 "$tmp/skipped" | sort | uniq -c | awk '{ n = $1; $1 = ""; printf "%s%d x%s", (NR > 1 ? ", " : ""), n, $0 }')"
    fi
    case " $topics " in
      *' accessibility '*) # only for code with screens, unless it was asked for by name
        git grep -l -z -I -E -e '<(html|body|form|input|button|img|label|select|template)[ />]|SwiftUI|UIKit|@Composable|tkinter|package:flutter|javafx|PyQt|PySide|Windows\.Forms' "$work" |
          tr '\0' '\n' | sed 's/^[^:]*://' > "$tmp/screens"
        screens=$(awk -F '\t' 'NR == FNR { file[$2] = 1; next } ($0 in file) { print; exit }' "$tmp/files" "$tmp/screens")
        if [ -z "$screens$asked" ]; then topics=${topics% accessibility}; left='accessibility (no screens found in these files)'; fi ;;
    esac
    new=$scope/.new.$$; rm -rf -- "$new"; mkdir "$new" || exit 2
    set -- "$(awk 'END { print NR }' "$tmp/files")" "$(awk '{ n += $1 } END { print n + 0 }' "$tmp/files")"
    plan=groups
    if [ "$1" -le 25 ] && [ "$2" -le 5000 ]; then plan=topics; fi
    if [ "$1" -le 10 ] && [ "$2" -le 300 ]; then plan=one; fi
    divide "$plan"
    mkdir "$new/answers" "$new/claims" "$new/verdicts"
    mv "$tmp/tree" "$new/tree.txt"; sort "$tmp/skipped" > "$new/skipped.txt"
    sort -t '	' -k 1n -k 2 "$tmp/docs" | cut -f 2 > "$new/documents.txt"
    [ "$kind" != change ] || mv "$tmp/change" "$new/change"
    printf '%s\n' "root=$root" "scope=$label" "kind=$kind" "from=$from" "to=$work" "files=$1" "lines=$2" "topics=$topics" \
      "left_out=$left" "started=$(date '+%Y-%m-%d %H:%M')" "commit=$(git rev-parse --short HEAD 2>/dev/null || echo none)" > "$new/run.txt"
    mv "$new" "$run" || exit 2
  fi
  printf '%s\n' "min=$min" "top=$top" "out=$out" > "$run/view.txt"

  echo "run=$run"
  grep -E '^(root|scope|from|to|files|lines|topics|left_out|started)=.' "$run/run.txt"
  [ -z "$out" ] || echo "out=$out"
  echo "state=$news"
  plan=$(names units txt | wc -l | tr -d ' ')
  echo "readers=$plan"
  for path in $(names units txt); do
    case $path in
      g[1-9] | g[1-9][0-9]*) [ "$plan" -le 20 ] || [ "$path" = g1 ] || continue; topic='' ;;
      *) topic=": $(sed -n '1s/^Topics: //p' "$run/units/$path.txt" | commas)" ;;
    esac
    echo "UNIT $path: $(awk 'NR > 1 { n++; s += $1 } END { print n " files, " s " lines" }' "$run/units/$path.txt")$topic"
    [ "$plan" -le 20 ] || [ "$path" != g1 ] || echo "UNIT and $((plan - 2)) more like it"
  done
  awk -F '\t' '{ n[$1]++; if (n[$1] <= 8) names[$1] = names[$1] (n[$1] > 1 ? ", " : "") $2 }
    END { for (why in n) print "SKIPPED " n[why] " " why ": " names[why] (n[why] > 8 ? ", ..." : "") }' "$run/skipped.txt" | sort
  echo "DOCUMENTS $(head -n 30 "$run/documents.txt" | tr '\n' ' ')"
  for path in "${here%/scripts}"/skills/coder-deep-review/references/*.md; do sed -n "s|^Applies to:|ADD-ON $path applies to|p" "$path"; done
  next_step
}

# ---- answers

# number, field, value of each field in an answer. Line ends inside a value become \001.
fields() {
  awk '
    function flush() {
      gsub(/\t/, " ", val); sub(/^[ \001]+/, "", val); sub(/[ \001]+$/, "", val)
      if (key != "") print num "\t" key "\t" (val == "" ? "-" : val); key = "" }
    { sub(/\r$/, "") }
    /^[ \t]*```/ { fence = !fence }
    !fence && /^## / { flush(); val = $0; sub(/^## +/, "", val); num = val + 0; if (num) { sub(/^[0-9]+[.:)]* */, "", val); key = "CLAIM" } next }
    { probe = $0; sub(/^[ \t]*[-*]? *\**/, "", probe)
      if (!fence && match(probe, /^(TOPIC|WHERE|CODE|GOES WRONG|REPAIR|ALSO|READ|NOT READ|VERDICT|SEVERITY|ORIGIN|PROBLEM|PLACES|EVIDENCE|PREVENT)\**:\**/)) {
        flush(); key = substr(probe, 1, RLENGTH); gsub(/[*:]/, "", key); val = substr(probe, RLENGTH + 1); next }
      if (key != "") val = val "\001" $0 }
    END { flush() }' "$1"
}

# Is the quoted code at its place? Says what is wrong, else nothing.
quoted() { # path:line, code
  local place=$1 old='' path line file
  case $place in *'(old)') old=1; place=${place%(old)}; place=${place% } ;; esac
  path=${place%:*}; line=${place##*:}
  file=$(fact root)/$path
  if [ -n "$old" ]; then
    file=$tmp/old; git -C "$(fact root)" show "$(fact from):$path" > "$file" 2>/dev/null || { echo "no file $path in the old version"; return; }
  fi
  [ -f "$file" ] || { echo "no file $path"; return; }
  CODE=$2 awk -v from="${line%-*}" -v to="${line#*-}" -v path="$path" '
    function flat(s) { gsub(/[ \t\r]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
    BEGIN { code = ENVIRON["CODE"]; sub(/\001.*/, "", code); quote[++n] = flat(code)
      while (code ~ /^`.*`$/ && length(code) > 2) { code = substr(code, 2, length(code) - 2); quote[++n] = flat(code) } }
    { text = flat($0); hit = 0; for (i = 1; i <= n; i++) if (index(text, quote[i])) hit = 1
      if (hit) { if (NR >= from + 0 && NR <= to + 0) { ok = 1; exit } far = NR > from ? NR - from : from - NR; if (!near || far < best) { near = NR; best = far } } }
    END { if (!ok) print (near ? "the quoted code is on line " near " of " path ", not on " from : "the quoted code is nowhere in " path) }' "$file"
}

# Prints a line for each problem of an answer. Returns 1 if there are any, 2 if there is no answer.
check_reader() {
  local n where code said
  [ -s "$run/answers/$1.md" ] || return 2
  fields "$run/answers/$1.md" > "$tmp/fields"
  {
    awk -F '\t' -v name="$1" -v every="$(fact topics)" '
      function plain(s) { gsub(/`/, "", s); sub(/^[ \t*-]+/, "", s); sub(/[ \t]+$/, "", s); return s }
      BEGIN { split(every, t, " "); for (i in t) topic[t[i]] = 1; split("TOPIC WHERE CODE GOES_WRONG REPAIR", need, " ") }
      FILENAME == ARGV[1] { if ($2 ~ /READ$/ && $3 != "-") told = 1 # not NR == FNR: without any field that file is empty
        if ($2 == "READ") { gsub(/\001/, ",", $3); k = split($3, part, ","); for (i = 1; i <= k; i++) read[plain(part[i])] = 1 }
        else if ($2 == "NOT READ") { k = split($3, part, "\001"); for (i = 1; i <= k; i++) not_read[++nots] = plain(part[i]) }
        else if ($1 > 0) { if ($2 == "CLAIM") { if ($1 in seen) print "finding " $1 ": the number is used twice"; seen[$1] = 1; order[++found] = $1 } gsub(/ /, "_", $2); value[$1, $2] = $3 }
        next }
      FNR == 1 || name == "x" { next }
      { ok = ($2 in read); for (i = 1; i <= nots && !ok; i++) ok = index(not_read[i], $2) == 1 && substr(not_read[i], length($2) + 1) ~ /^ *(:|$)/
        if (!ok) missing = missing (missing == "" ? "" : ", ") $2 }
      END {
        for (i = 1; i <= found; i++) { n = order[i]
          for (k = 1; k <= 5; k++) if (value[n, need[k]] == "" || value[n, need[k]] == "-") { f = need[k]; gsub(/_/, " ", f); print "finding " n ": " f " is missing" }
          if (value[n, "TOPIC"] != "" && !(plain(value[n, "TOPIC"]) in topic)) print "finding " n ": TOPIC is one of: " every
          where = value[n, "WHERE"]; gsub(/`/, "", where); sub(/\001.*/, "", where)
          if (where != "" && where !~ /:[0-9]+(-[0-9]+)?( *\(old\))?$/) print "finding " n ": WHERE needs one path:line and nothing after it; more places go under ALSO" }
        if (missing != "") print "neither under READ nor under NOT READ: " missing
        else if (!told) print "it names no file under READ or NOT READ" }' "$tmp/fields" "$run/units/$1.txt"
    while IFS=$'\t' read -r n where code; do
      said=$(quoted "$where" "$code"); [ -z "$said" ] || echo "finding $n: $said"
    done < <(awk -F '\t' '$2 == "WHERE" { w = $3; gsub(/`/, "", w); sub(/\001.*/, "", w); where[$1] = w } $2 == "CODE" && $3 != "-" { code[$1] = $3 }
      END { for (n in code) if (where[n] ~ /:[0-9]+(-[0-9]+)?( *\(old\))?$/) print n "\t" where[n] "\t" code[n] }' "$tmp/fields" | sort -n)
  } > "$tmp/problems"
  sed "s/^/PROBLEM $1: /" "$tmp/problems"
  [ ! -s "$tmp/problems" ]
}
check_checker() {
  [ -s "$run/verdicts/$1.md" ] || return 2
  { fields "$run/claims/$1.md" | awk -F '\t' '$2 == "CLAIM" { print "0\tASKED\t" $1 }'; fields "$run/verdicts/$1.md"; } |
    awk -F '\t' -v kind="$(fact kind)" '
      function need(n, f) { if (v[n, f] == "" || v[n, f] == "-") { print "claim " n ": " f " is missing"; return 0 } return 1 }
      { gsub(/[`*]/, "", $3) }
      $2 == "ASKED" { ask[++asked] = $3; next }
      { v[$1, $2] = $3 }
      END { for (i = 1; i <= asked; i++) { n = ask[i]; if (!need(n, "VERDICT")) continue
        said = v[n, "VERDICT"]; if (said !~ /^(CONFIRMED|PLAUSIBLE|REJECTED)/) { print "claim " n ": VERDICT is CONFIRMED, PLAUSIBLE or REJECTED"; continue }
        need(n, "EVIDENCE"); if (said ~ /^REJECTED/) continue
        if (said ~ /^CONFIRMED/ && v[n, "EVIDENCE"] !~ /:[0-9]/) print "claim " n ": EVIDENCE names no path:line, so it is not CONFIRMED"
        if (need(n, "SEVERITY") && v[n, "SEVERITY"] !~ /^(critical|high|medium|low)/) print "claim " n ": SEVERITY is critical, high, medium or low"
        if (kind == "change" && need(n, "ORIGIN") && v[n, "ORIGIN"] !~ /^(introduced|made reachable|already there)/) print "claim " n ": ORIGIN is introduced, made reachable or already there"
        need(n, "PROBLEM"); need(n, "REPAIR")
        if (need(n, "PLACES")) { k = gsub(/:[0-9]/, "&", v[n, "PLACES"]); if (!k) print "claim " n ": PLACES needs path:line"; if (k > 2) need(n, "PREVENT") } } }' > "$tmp/problems"
  sed "s/^/PROBLEM $1: /" "$tmp/problems"
  [ ! -s "$tmp/problems" ]
}
check_answer() {
  case $1 in
    c*) [ -f "$run/claims/$1.md" ] || die "no checker $1"; check_checker "$1" ;;
    *) [ -f "$run/units/$1.txt" ] || die "no reader $1"; check_reader "$1" ;;
  esac
}

# ---- what comes next

names() { find "$run/$1" -name "*.$2" | sed 's/.*\///; s/\.[a-z]*$//' | sed 's/^\([a-z]*\)\([0-9]*\)$/\1 \2/' | sort -k 1,1 -k 2n | tr -d ' '; }
candidates() { # id, topic, where, code, claim, goes wrong, also
  local name
  for name in $(names answers md); do
    fields "$run/answers/$name.md" | awk -F '\t' -v name="$name" '
      $1 > 0 { if ($2 == "CLAIM") order[++k] = $1; v[$1, $2] = $3 }
      function f(n, key) { return v[n, key] == "" ? "-" : v[n, key] }
      END { for (i = 1; i <= k; i++) { n = order[i]; w = f(n, "WHERE"); a = f(n, "ALSO"); gsub(/`/, "", w); gsub(/`/, "", a); gsub(/\001/, " ", a)
        print name "." n "\t" f(n, "TOPIC") "\t" w "\t" f(n, "CODE") "\t" f(n, "CLAIM") "\t" f(n, "GOES WRONG") "\t" a } }'
  done
}
# Turns merge.txt into merged.txt (number, ids) and dropped.txt (id, reason); prints what is wrong with it.
read_merge() {
  awk -v tmp="$tmp" '
    NR == FNR { split($0, f, "\t"); known[f[1]] = 1; order[++n] = f[1]; next }
    { sub(/\r$/, ""); gsub(/[`*]/, ""); sub(/^[ \t-]+/, "") }
    /^$/ { next }
    /^[Dd]rop/ { rest = $0; sub(/^[Dd]rop[a-z]*[ :=]*/, "", rest); one = rest; sub(/[ :].*/, "", one); sub(/^[^ :]*[ :-]*/, "", rest); take(one)
      if (rest == "") print one ": dropped without a reason"; print one "\t" rest > (tmp "/dropped"); next }
    /^[0-9]+/ { num = $0 + 0; rest = $0; sub(/^[0-9]+[ .:=]*/, "", rest); gsub(/,/, " ", rest); k = split(rest, id, " ")
      if (num in used) print num ": the number is used twice"; used[num] = 1
      if (!k) print num ": names no candidate"; for (i = 1; i <= k; i++) take(id[i]); print num "\t" rest > (tmp "/merged"); next }
    { print "not understood: " $0 }
    function take(id) { if (!(id in known)) print id ": no such candidate"; else if (id in gone) print id ": is named twice"; gone[id] = 1 }
    END { for (i = 1; i <= n; i++) if (!(order[i] in gone)) print order[i] ": is missing" }' "$tmp/candidates" "$run/merge.txt"
  touch "$tmp/dropped" "$tmp/merged"
}
write_claims() {
  rm -f -- "$run"/claims/*.md "$run"/verdicts/*.md
  awk -F '\t' '
    NR == FNR { cand[$1] = $0; next }
    { k = split($2, id, " "); split(cand[id[1]], f, "\t"); also = f[7] == "-" ? "" : f[7]; topics = f[2]
      for (i = 2; i <= k; i++) { split(cand[id[i]], g, "\t"); if (g[3] != f[3]) also = also (also == "" ? "" : ", ") g[3]
        if (g[7] != "-") also = also (also == "" ? "" : ", ") g[7]; if (index(topics, g[2]) == 0) topics = topics ", " g[2] }
      print f[3] "\t" $1 "\t" topics "\t" f[4] "\t" f[5] "\t" f[6] "\t" (also == "" ? "-" : also) }' "$tmp/candidates" "$tmp/merged" | sort |
    awk -F '\t' -v folder="$run/claims/c" '
      { file = folder (int((NR - 1) / 6) + 1) ".md"; gsub(/\001/, "\n"); print "## " $2 ". " $5 "\nTOPIC: " $3 "\nWHERE: " $1 "\nCODE: " $4 "\nGOES WRONG: " $6 (($7 == "-") ? "" : "\nALSO: " $7) "\n" > file }'
  cksum < "$run/merge.txt" > "$run/merge.sum"
}
moved() { # has the code changed since the audit began?
  list_tree "$tmp/now" "$(fact root)" "${run%/*}/reports"
  cmp -s "$tmp/now" "$run/tree.txt" || changed_files "$run/tree.txt" "$tmp/now"
}
ready() {
  [ ! -s "$run/notes.md" ] || echo "NOTES there are some from an earlier session: $run/notes.md"
  echo "NEXT report"
}
next_step() {
  local name open='' said
  said=$(moved) || die "cannot compare the code with that at the start of the audit"
  [ -z "$said" ] || { echo "MOVED since the audit began: $said"; echo "NEXT report"; return 1; }
  for name in $(names units txt); do
    if check_reader "$name" > "$tmp/said"; then echo "DONE $name: $(awk -F '\t' '$2 == "CLAIM"' "$tmp/fields" | wc -l | tr -d ' ') candidates"; grep '	NOT READ	' "$tmp/fields" | cut -f 3 | tr '\001' '\n' | grep -viE '^(-|none.*)$' | sed "s/^/NOT READ by $name: /"
    else cat "$tmp/said"; open="$open $name"; fi
  done
  [ -z "$open" ] || { echo "NEXT read$open"; return 0; }
  candidates > "$tmp/candidates"
  [ -s "$tmp/candidates" ] || { ready; return 0; }
  if [ -s "$run/merge.txt" ]; then
    said=$(read_merge)
    if [ -n "$said" ]; then printf '%s\n' "$said" | sed 's/^/PROBLEM merge.txt: /'; echo "NEXT merge"; return 1; fi
  else
    awk -F '\t' '{ gsub(/\001/, " "); print $1 " [" $2 "] " $3 " " $5 "\n    " $6 ($7 == "-" ? "" : "\n    also: " $7) }' "$tmp/candidates"
    echo "NEXT merge"; return 0
  fi
  [ "$(cksum < "$run/merge.txt")" = "$(cat "$run/merge.sum" 2>/dev/null)" ] || write_claims
  for name in $(names claims md); do
    if check_checker "$name" > "$tmp/said"; then echo "DONE $name"; else cat "$tmp/said"; open="$open $name"; fi
  done
  if [ -n "$open" ]; then echo "NEXT check$open"; else ready; fi
}

# ---- the report

report() {
  local name min top out said incomplete='' last list=$run/report.md total checkers
  min=$(sed -n 's/^min=//p' "$run/view.txt"); top=$(sed -n 's/^top=//p' "$run/view.txt"); out=$(sed -n 's/^out=//p' "$run/view.txt")
  add() { incomplete="$incomplete${incomplete:+; }$1"; }
  said=$(moved) || add "the code could not be compared with that at the start"
  [ -z "$said" ] || add "the code moved during the audit, $said"
  : > "$tmp/not-read"
  for name in $(names units txt); do
    check_reader "$name" > /dev/null; case $? in 0) ;; *) add "no usable answer from reader $name" ;; esac
    [ ! -f "$run/answers/$name.md" ] || [ "$name" = x ] || fields "$run/answers/$name.md" | awk -F '\t' -v name="$name" '$2 == "NOT READ" { k = split($3, p, "\001"); for (i = 1; i <= k; i++) if (tolower(p[i]) !~ /^[ -]*(none.*)?$/) print name ": " p[i] }' >> "$tmp/not-read"
  done
  [ ! -s "$tmp/not-read" ] || add "$(wc -l < "$tmp/not-read" | tr -d ' ') files not read"
  candidates > "$tmp/candidates"; : > "$tmp/merged"; : > "$tmp/dropped"
  if [ -s "$tmp/candidates" ]; then
    if [ -s "$run/merge.txt" ] && [ -z "$(read_merge)" ]; then
      [ "$(cksum < "$run/merge.txt")" = "$(cat "$run/merge.sum" 2>/dev/null)" ] || add "the claims were not given out after the last merge"
      for name in $(names claims md); do check_checker "$name" > /dev/null || add "no usable answer from checker $name"; done
    else add "the candidates were not merged and checked"; fi
  fi
  for name in $(names claims md); do
    fields "$run/claims/$name.md" | sed 's/^/claim	/'
    [ ! -f "$run/verdicts/$name.md" ] || fields "$run/verdicts/$name.md" | sed 's/^/verdict	/'
  done | awk -F '\t' '
    function f(kind, n, key) { return v[kind, n, key] == "" ? "-" : v[kind, n, key] }
    { v[$1, $2, $3] = $4; if ($1 == "claim" && $3 == "CLAIM") order[++k] = $2 }
    END { rank["critical"] = 1; rank["high"] = 2; rank["medium"] = 3; rank["low"] = 4
      for (i = 1; i <= k; i++) { n = order[i]; said = f("verdict", n, "VERDICT"); gsub(/[`*]/, "", said); sub(/[^A-Z].*/, "", said)
        sev = tolower(f("verdict", n, "SEVERITY")); gsub(/[`*]/, "", sev); sub(/[^a-z].*/, "", sev); if (!(sev in rank)) sev = said == "REJECTED" ? "low" : "medium"
        if (said == "") said = "UNCHECKED"
        old = f("verdict", n, "ORIGIN") ~ /already there/ ? "old" : "new"; if (said == "REJECTED") old = "rejected"
        problem = f("verdict", n, "PROBLEM"); if (problem == "-") problem = f("claim", n, "CLAIM"); gsub(/\001/, " ", problem)
        proof = f("verdict", n, "EVIDENCE"); if (proof == "-") proof = f("claim", n, "GOES WRONG") "\001Nobody has checked this."
        print rank[sev] "\t" (said == "CONFIRMED" ? 1 : 2) "\t" f("claim", n, "WHERE") "\t" old "\t" sev "\t" tolower(said) "\t" f("claim", n, "TOPIC") "\t" problem "\t" f("claim", n, "CODE") "\t" proof "\t" f("verdict", n, "REPAIR") "\t" f("verdict", n, "PLACES") "\t" f("verdict", n, "PREVENT") "\t" f("verdict", n, "ORIGIN") } }' |
    sort -t '	' -k 1,1n -k 2,2n -k 3 > "$tmp/final"
  total=$(awk -F '\t' '$4 == "new" { n[$5]++ } END { print n["critical"] + 0 " critical, " n["high"] + 0 " high, " n["medium"] + 0 " medium, " n["low"] + 0 " low" }' "$tmp/final")
  checkers=$(names claims md | wc -l | tr -d ' ')
  if [ -n "$incomplete" ]; then last="DEEP REVIEW INCOMPLETE ($incomplete; so far $total)"
  elif grep -q '	new	' "$tmp/final"; then last="DEEP REVIEW FINDINGS ($total)"
  else last="DEEP REVIEW PASS"; fi

  {
    echo "# Deep review of $(basename "$(fact root)"): $(fact scope)"
    echo
    echo "$(fact files) files with about $(fact lines) lines, as they were on $(fact started): commit $(fact commit) and the uncommitted work."
    echo "Topics: $(fact topics | commas).$(fact left_out | sed 's/^\(..*\)$/ Left out: \1./')"
    echo
    awk -F '\t' -v min="$min" -v top="$top" -v total="$total" -v seen="$tmp/seen" '
      function lines(s) { gsub(/\001/, "\n", s); return s }
      function clean(s) { gsub(/`/, "", s); sub(/\001.*/, "", s); return s }
      BEGIN { limit["critical"] = 1; limit["high"] = 2; limit["medium"] = 3; limit["low"] = 4 }
      $4 == "new" { all++; if ($6 != "confirmed") open++
        if ($5 != "critical" && ($1 > limit[min] || (top + 0 && shown >= top + 0))) { hidden++; by[$5]++; next }
        row[++shown] = $0; next }
      $4 == "old" { old[++olds] = $0; next }
      { no[++nos] = $0 }
      END {
        print "**" total "**" (open ? ", of which " open " plausible but not proven." : ".")
        if (hidden) { text = hidden " more not listed (" (by["high"] ? by["high"] " high, " : "") (by["medium"] ? by["medium"] " medium, " : "") (by["low"] ? by["low"] " low, " : "")
          sub(/, $/, ")", text); text = text ", because of" (min != "low" ? " --min " min : "") (top + 0 ? " --top " top : "") "."; print "\n" text; rest = "HIDDEN " text }
        print "\n## Blocks a release\n"
        for (i = 1; i <= shown; i++) { split(row[i], f, "\t")
          print i ". " f[5] ", " f[6] ", " f[7] ", " clean(f[3]) ": " f[8] > seen
          if (f[1] < 3) { blocks++; print "- **" i ". " f[8] "** (" f[5] ", " f[6] ", `" clean(f[3]) "`)" (f[6] == "confirmed" ? "" : " Not proven: settle the open step first.") } }
        if (!blocks) print "Nothing" (by["high"] ? " that is listed here." : ".")
        print "\n## Findings, worst first"
        if (!shown) print "\nNone" (hidden ? " that is listed here." : ".")
        for (i = 1; i <= shown; i++) { split(row[i], f, "\t")
          print "\n### " i ". " f[8] "\n\n" f[5] ", " f[6] ", " f[7] ", `" clean(f[3]) "`" (f[14] == "-" ? "" : ", " f[14]) "\n\n    " clean(f[9]) "\n\n" lines(f[10])
          if (f[11] != "-") print "\n**Repair:** " lines(f[11])
          k = gsub(/:[0-9]/, "&", f[12]); if (k > 1) print "\n**Places (" k "):** " lines(f[12])
          if (f[13] != "-") print "\n**To prevent it:** " lines(f[13]) }
        if (rest != "") print rest > seen
        if (olds) { print "\n## There before the change\n"; for (i = 1; i <= olds; i++) { split(old[i], f, "\t"); print "- `" clean(f[3]) "` (" f[5] ", " f[6] ") " f[8]; print "OLDER " f[5] ", " f[6] ", " clean(f[3]) ": " f[8] > seen } }
        if (nos) { print "\n## Claims that a check disproved\n"; for (i = 1; i <= nos; i++) { split(no[i], f, "\t"); gsub(/\001/, " ", f[10]); print "- `" clean(f[3]) "` " f[8] " **No:** " f[10] } }
      }' "$tmp/final"
    if [ -s "$tmp/dropped" ]; then
      printf '\n## Dropped without a check\n\n'
      awk -F '\t' 'NR == FNR { what[$1] = $5; where[$1] = $3; next } { print "- `" where[$1] "` " what[$1] " (" $2 ")" }' "$tmp/candidates" "$tmp/dropped"
    fi
    printf '\n## Who covered what\n\n| Reader | Topics | Files | Lines | Raised |\n|---|---|---|---|---|\n'
    for name in $(names units txt); do
      echo "| $name | $(sed -n '1s/^Topics: //p' "$run/units/$name.txt" | commas) | $(awk 'NR > 1 { n++; s += $1 } END { print n " | " s }' "$run/units/$name.txt") | $(grep -c "^$name\\." "$tmp/candidates") |"
    done
    printf '\n%s\n\n' "$(wc -l < "$tmp/final" | tr -d ' ') claims were given out for a check, in $checkers lots."
    for name in $(names units txt); do
      case $name in x) continue ;; r1) echo "- every reader:" ;; r*) continue ;; *) echo "- $name:" ;; esac
      awk -F '\t' 'NR > 1 { print "  " (n++ ? ", " : "") "`" $2 "`" ($3 == "-" ? "" : " (" $3 ")") }' "$run/units/$name.txt"
    done | awk '/^- / { if (line != "") print line; line = $0; next } { sub(/^  /, ""); line = line (line ~ /:$/ ? " " : "") $0 } END { print line }'
    printf '\n## Not covered\n\n'
    { sed 's/^/- not read by /' "$tmp/not-read"
      awk -F '\t' '{ n[$1]++; names[$1] = names[$1] (n[$1] > 1 ? ", " : "") "`" $2 "`" } END { for (why in n) print "- " why (why == "document" ? ", read for its rules only" : "") ": " names[why] }' "$run/skipped.txt" | sort
      [ -z "$incomplete" ] || echo "- $incomplete"; } > "$tmp/uncovered"
    if [ -s "$tmp/uncovered" ]; then cat "$tmp/uncovered"; else echo "Nothing was left out."; fi
    [ ! -s "$run/notes.md" ] || { printf '\n## Notes\n\n'; cat "$run/notes.md"; }
    printf '\n%s\n' "$last"
  } | sed 's/[ 	]*$//' > "$list"

  echo "REPORT $list"
  [ -z "$out" ] || echo "COPY IT TO $out"
  [ ! -f "$tmp/seen" ] || cat "$tmp/seen"
  echo "DISPROVED $(grep -c '	rejected	' "$tmp/final"), DROPPED $(wc -l < "$tmp/dropped" | tr -d ' '), READERS $(names units txt | wc -l | tr -d ' '), LOTS CHECKED $checkers"
  echo "$last"
}

[ $# -gt 0 ] || die "usage: audit-run.sh open|check|next|report ..."
action=$1; shift
case $action in
  open) open_run "$@" ;;
  check | next | report)
    run=${1-}; run=${run%/}
    case $run in "$state"/*) ;; *) die "not a folder of an audit: $run" ;; esac
    case $run in */../*) die "not a folder of an audit: $run" ;; esac
    [ -f "$run/run.txt" ] || die "not a folder of an audit: $run"
    case $action in
      check)
        [ $# -eq 2 ] || die "usage: audit-run.sh check RUN NAME"
        check_answer "$2"; case $? in 0) echo "OK $2" ;; 2) echo "PROBLEM $2: no answer yet"; exit 1 ;; *) exit 1 ;; esac ;;
      next) next_step ;;
      report) report ;;
    esac ;;
  *) die "unknown command $action" ;;
esac
