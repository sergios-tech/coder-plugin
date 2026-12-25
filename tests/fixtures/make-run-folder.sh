#!/usr/bin/env bash
# Create a small project and, beside it, the folder of a coder-loop run that worked on it.
#   bash make-run-folder.sh [--clean] <new folder>
# <new folder>/ledger is the repository: Python, branch `main`, a passing `python3 -m unittest`.
# <new folder>/ledger-exports is the run, in the formats of skills/coder-loop/state-format.md: units A, B
# and C are SHIPPED and since merged into main, unit D is PARKED.
#
# Planted, for coder-retro to find:
#   - A, B and C each opened a file without naming its encoding. Every review had to repair that, in C twice,
#     and main still has two such places: ledger/store.py and ledger/reports/summary.py.
#   - A and C each forgot to list their report in docs/reports.md. tools/check_docs.py notices that, but
#     neither the tests nor the CI workflow nor any document runs it.
#   - D stopped because nothing says which currency the reports are in.
#   - B had one typing mistake in a docstring, which matters to nobody.
# With --clean, all four units passed everything at once, and main has none of these places.
#
# The run is no longer in ~/.local/state/sergios-tech/loops/. To let a skill find it by itself, move it there.
# Refuses when <new folder> exists and is not empty. Prints the two paths.
# shellcheck disable=SC2016
set -euo pipefail

clean=''
[ "${1-}" = --clean ] && { clean=1; shift; }
[ "$#" -eq 1 ] && [ -n "$1" ] || { echo "usage: bash make-run-folder.sh [--clean] <new folder>" >&2; exit 2; }
if [ -e "$1" ] && { [ ! -d "$1" ] || [ -n "$(ls -A "$1")" ]; }; then
  echo "make-run-folder: $1 exists and is not empty" >&2
  exit 1
fi
profile=$(cd "$(dirname "$0")/../.." && pwd)/skills/coder-loop/profiles/default.md
mkdir -p "$1"
top=$(cd "$1" && pwd)
repo=$top/ledger run=$top/ledger-exports
mkdir -p "$repo" "$run/locks"
cd "$repo"

git init -q -b main
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false
commit() { # minute after 09:00, subject -> commits everything and prints the commit
  local at="2026-03-02T09:$1:00Z"
  git add -A
  GIT_AUTHOR_DATE=$at GIT_COMMITTER_DATE=$at git commit -q -m "$2"
  git rev-parse HEAD
}
short() { printf '%.7s' "$1"; }
# The text of a clean run and of the other one differ in these places only.
if [ -n "$clean" ]; then utf8=', encoding="utf-8"' only='encoding="utf-8"'; else utf8='' only=''; fi

# ---- the project
mkdir -p ledger/reports tests tools docs .github/workflows
printf '__pycache__/\n*.pyc\n' > .gitignore
cat > README.md <<'MD'
# ledger

Keeps a list of bank entries in a JSON file and writes reports about them.

- Tests: `python3 -m unittest`
- Reports: see `docs/reports.md`
MD
cat > docs/reports.md <<'MD'
# Reports

Every report is a module in `ledger/reports/` with a function `write(entries, path)`.

- `summary`: the total of all entries
MD
cat > .github/workflows/test.yml <<'YML'
name: Tests
on: push
jobs:
  unit:
    name: Unit tests
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - run: python3 -m unittest
YML
cat > tools/check_docs.py <<'PY'
"""Fail when a report in ledger/reports/ is not listed in docs/reports.md."""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def missing():
    text = (ROOT / "docs/reports.md").read_text(encoding="utf-8")
    names = sorted(path.stem for path in (ROOT / "ledger/reports").glob("*.py"))
    return [name for name in names if name != "__init__" and "`%s`" % name not in text]


if __name__ == "__main__":
    for name in missing():
        print("docs/reports.md does not list %s" % name)
    sys.exit(1 if missing() else 0)
PY
touch ledger/__init__.py ledger/reports/__init__.py tests/__init__.py
cat > ledger/store.py <<PY
"""Reads and writes the list of entries. An entry has a day, a text and an amount in cents."""
import json


def load(path):
    with open(path$utf8) as source:
        return json.load(source)
PY
cat > ledger/reports/summary.py <<PY
"""The total of all entries."""


def write(entries, path):
    total = sum(entry["cents"] for entry in entries)
    with open(path, "w"$utf8) as target:
        target.write("Total: %.2f\n" % (total / 100))
PY
cat > tests/test_summary.py <<'PY'
import json
import tempfile
import unittest
from pathlib import Path

from ledger import store
from ledger.reports import summary


class SummaryTest(unittest.TestCase):
    def test_total(self):
        with tempfile.TemporaryDirectory() as folder:
            source, target = Path(folder, "entries.json"), Path(folder, "summary.txt")
            source.write_text(json.dumps([{"day": "2026-01-31", "text": "Rent", "cents": -65000}]), encoding="utf-8")
            summary.write(store.load(source), target)
            self.assertEqual(target.read_text(encoding="utf-8"), "Total: -650.00\n")
PY
base=$(commit 00 "Start the ledger package")

# ---- the code of the units. $1 is what comes after the other arguments of a call that opens a file.
csv_export() {
  cat > ledger/reports/csv_export.py <<PY
"""All entries as a table for a spreadsheet."""
import csv


def write(entries, path):
    with open(path, "w", newline=""$1) as target:
        table = csv.writer(target)
        table.writerow(["day", "text", "amount"])
        for entry in entries:
            table.writerow([entry["day"], entry["text"], "%.2f" % (entry["cents"] / 100)])
PY
}
bank() { # ..., word
  cat > ledger/bank.py <<PY
"""Reads the $2 that a bank offers for download."""


def read(path):
    entries = []
    with open(path$1) as source:
        for line in source:
            day, text, amount = line.rstrip("\n").split(";")
            entries.append({"day": day, "text": text, "cents": round(float(amount) * 100)})
    return entries
PY
}
monthly() { # for reading, for writing
  cat > ledger/reports/monthly.py <<PY
"""One line for each month. Lines that the file already has are kept."""


def write(entries, path):
    months = {}
    for entry in entries:
        month = entry["day"][:7]
        months[month] = months.get(month, 0) + entry["cents"]
    old = path.read_text($1) if path.exists() else ""
    new = "".join("%s %.2f\n" % (month, months[month] / 100) for month in sorted(months))
    path.write_text(old + new$2)
PY
}
unit_test() { # name, import line, the lines of the test
  local file=tests/test_$1.py
  {
    printf 'import tempfile\nimport unittest\nfrom pathlib import Path\n\n%s\n\n\n' "$2"
    printf 'class Test(unittest.TestCase):\n    def test_%s(self):\n' "$1"
    printf '        with tempfile.TemporaryDirectory() as folder:\n            path = Path(folder, "file")\n'
  } > "$file"
  shift 2
  printf '            %s\n' "$@" >> "$file"
}
entry='{"day": "2026-01-31", "text": "Rent", "cents": -65000}'
listed() { printf -- '- `%s`: %s\n' "$1" "$2" >> docs/reports.md; }

git checkout -q -b A-export-entries-as-csv
csv_export "$utf8"
unit_test csv_export 'from ledger.reports import csv_export' \
  "csv_export.write([$entry], path)" 'self.assertIn("2026-01-31,Rent,-650.00", path.read_text(encoding="utf-8"))'
[ -z "$clean" ] || listed csv_export "all entries as a table for a spreadsheet"
a1=$(commit 06 "A: Export entries as CSV") a2=''
if [ -z "$clean" ]; then
  csv_export ', encoding="utf-8"'
  listed csv_export "all entries as a table for a spreadsheet"
  a2=$(commit 11 "A: Write the export as UTF-8 and list it")
fi

git checkout -q -b C-monthly-report
monthly "$only" "$utf8"
unit_test monthly 'from ledger.reports import monthly' \
  "monthly.write([$entry], path)" 'self.assertEqual(path.read_text(encoding="utf-8"), "2026-01 -650.00\n")'
[ -z "$clean" ] || listed monthly "one line for each month"
c1=$(commit 24 "C: Add the monthly report") c2='' c3=''
if [ -z "$clean" ]; then
  monthly '' ', encoding="utf-8"'
  listed monthly "one line for each month"
  c2=$(commit 29 "C: Write the report as UTF-8 and list it")
  monthly 'encoding="utf-8"' ', encoding="utf-8"'
  c3=$(commit 35 "C: Read the old lines as UTF-8")
fi

git checkout -q -b B-import-a-bank-statement main
if [ -n "$clean" ]; then bank "$utf8" statement; else bank '' statment; fi
unit_test bank 'from ledger import bank' \
  'path.write_text("2026-01-31;Rent;-650.00\n", encoding="utf-8")' "self.assertEqual(bank.read(path), [$entry])"
b1=$(commit 05 "B: Import a bank statement") b2=''
if [ -z "$clean" ]; then
  bank ', encoding="utf-8"' statement
  b2=$(commit 10 "B: Read the statement as UTF-8")
fi

git branch -q D-report-in-the-reporting-currency main
d1=$base
if [ -n "$clean" ]; then
  git checkout -q D-report-in-the-reporting-currency
  printf '\nAmounts are in euros.\n' >> README.md
  d1=$(commit 07 "D: Say which currency the reports are in")
fi
git checkout -q main
for branch in A-export-entries-as-csv B-import-a-bank-statement C-monthly-report; do
  GIT_AUTHOR_DATE=2026-03-02T10:30:00Z GIT_COMMITTER_DATE=2026-03-02T10:30:00Z \
    git merge -q --no-ff -m "Merge branch '$branch'" "$branch"
done
[ -z "$clean" ] || GIT_AUTHOR_DATE=2026-03-02T10:31:00Z GIT_COMMITTER_DATE=2026-03-02T10:31:00Z \
  git merge -q --no-ff -m "Merge branch 'D-report-in-the-reporting-currency'" D-report-in-the-reporting-currency

# ---- the run folder
cd "$run"
cat > UNITS.md <<'MD'
## A: Export entries as CSV
Lane: ledger
Split: none
Depends: none
Route: inline
Done-check: none
Existing: none
Requirement:
  A report `csv_export` writes all entries as a table with day, text and amount.

  **Done when:** `python3 -m unittest` passes.

## B: Import a bank statement
Lane: ledger
Split: none
Depends: none
Route: inline
Done-check: none
Existing: none
Requirement:
  `ledger/bank.py` reads a statement with one `day;text;amount` per line into entries.

  **Done when:** `python3 -m unittest` passes.

## C: Monthly report
Lane: ledger
Split: none
Depends: A
Route: inline
Done-check: none
Existing: none
Requirement:
  A report `monthly` writes one line per month and keeps the lines that the file already has.

  **Done when:** `python3 -m unittest` passes.

## D: Report in the reporting currency
Lane: ledger
Split: none
Depends: none
Route: inline
Done-check: none
Existing: none
Requirement:
  Every report names the reporting currency behind each amount.

  **Done when:** `python3 -m unittest` passes.
MD

cat > launch-sheet.md <<MD
# Launch sheet: ledger-exports

Source: $top/exports.md
Profile: $profile
Run folder: $run
Switches: ship=local
Notes: none

## Units

| Unit | Title | Lane | Base | Route | Ship | Stack parent | Existing |
|---|---|---|---|---|---|---|---|
| A | Export entries as CSV | ledger | main | inline | local | none | none |
| B | Import a bank statement | ledger | main | inline | local | none | none |
| C | Monthly report | ledger | A-export-entries-as-csv | inline | local | A | none |
| D | Report in the reporting currency | ledger | main | inline | local | none | none |

Splits: none

## Not ready

Skipped keys: none

none

## Order and serialization

- Ready at start: A, B, D. Dispatch order: A, B, D, then C once A is \`SHIPPED\`. Concurrent workers: 3.
- Same-lane rule: \`worktree\` mode; any units run together.
- Merges: none at level \`local\`.
- Locks: \`verify\`, stages 2, 4 and 5, wait limit 120 minutes.
- Profile items: none.

## Policy

- recommendations: off. A question the launch answers do not cover parks and is put to you.
- Plan route: none. Parallel: 3. Dry run: no.
- Open decisions of the plan: none.
- Steps that can't be undone: none. Approving the sheet approves exactly these steps.

## Stages

Gate commands, lane ledger at \`main\`:

- \`python3 -m unittest\` (language default)

CI steps not covered, lane ledger: CI only: none

## Writes

Every level: **applies**

- files under \`<run folder>\`

Merge method per lane: none. Done transition: none.

## Hard stops

- Any write not on the launch sheet.
MD

report() { # unit, round, base, head, files, lines, flag, last line, finding rows...
  local unit=$1 round=$2 from=$3 to=$4 files=$5 lines=$6 flag=$7 last=$8 checkers='0 checkers, no candidates to check'
  shift 8
  [ "$#" -eq 0 ] || checkers="1 independent checker for $# findings"
  {
    printf '# Review round %s: %s\n\n' "$round" "$unit"
    printf '1. Scope and effort: base %s to %s, %s files, %s lines, medium%s.\n' "$from" "$(short "$to")" "$files" "$lines" "$flag"
    printf '2. Reviewers: 5 independent searchers (new code, lost guarantees, connected code, security, intent); %s. No written project rules exist, so the project-rules search was dropped.\n' "$checkers"
    if [ "$#" -eq 0 ]; then
      printf '3. Findings: none. Nothing fixed.\n'
    else
      printf '3. Findings:\n\n| # | verdict | severity | origin | file:line | problem and trigger | suggested fix | status |\n|---|---|---|---|---|---|---|---|\n'
      printf '%s\n' "$@"
      printf '\n'
    fi
    printf '4. Rejected: none.\n5. Not covered: nothing. Fingerprint unchanged at the end.\n\n%s\n' "$last"
  } > "$unit/review-$round.md"
}
evidence=''
note() { # stage, result, text, commit, time
  evidence="$evidence- $1 | $2 | $3 | Head $(short "$4") | 2026-03-02T$5:00Z
"
}
tests() { note "2 Gates" PASS "python3 -m unittest: Ran $1 tests, OK (no typecheck, lint or build command detected)" "$2" "$3"; }
ship() { # tests, commit, time of verify, time of the full checks
  note "4 Verify" PASS "VERIFY PASS" "$2" "$3"
  note "5 Full checks" PASS "python3 -m unittest: Ran $1 tests, OK, exit 0" "$2" "$4"
  note "6 Ship" SKIPPED "level local: nothing pushed" "$2" "$4"
  note "7 Done" SKIPPED "no done transition" "$2" "$4"
}
state() { # unit, title, stage, head, round, status, dispatch, updated, branch, base; the rest of the file is read
  {
    printf '# %s: %s\n\nStage: %s\nHead: %s\nRound: %s\nStatus: %s\n' "$1" "$2" "$3" "$4" "$5" "$6"
    printf 'Dispatch: 2026-03-02T%s:00Z\nUpdated: 2026-03-02T%s:00Z\nBranch: %s\nBase: %s\nWorktree: %s\n' "$7" "$8" "$9" "${10}" "$run/wt/$1-ledger"
    printf '\n## Evidence\n%s\n## Decisions\n| # | Question | Options | Chosen | Why |\n|---|---|---|---|---|\n' "$evidence"
    cat
  } > "$1/STATE.md"
  evidence=''
}
encoding='without an encoding, so the text depends on the machine: an entry "Café" is'
mkdir A B C D

note "0 Prepare" PASS "worktree added at $(short "$base") from main; no declared dependencies" "$base" 09:03
note "1 Implement" PASS "$a1; python3 -m unittest tests.test_csv_export: Ran 1 test, OK" "$a1" 09:06
tests 2 "$a1" 09:07
if [ -n "$clean" ]; then
  report A 1 main "$a1" 3 24 ", --fix" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 1)" "$a1" 09:10
  ship 2 "$a1" 09:12 09:13
  state A "Export entries as CSV" "7 Done" "$a1" 1 SHIPPED 09:02 09:13 A-export-entries-as-csv main < /dev/null
else
  report A 1 main "$a1" 2 23 ", --fix" "REVIEW FINDINGS (0 confirmed, 0 plausible, 2 fixed)" \
    "| 1 | CONFIRMED | medium | introduced | ledger/reports/csv_export.py:6 | \`open(path, \"w\", newline=\"\")\` $encoding written as Latin-1 on one and as UTF-8 on another | \`encoding=\"utf-8\"\` | fixed |" \
    "| 2 | CONFIRMED | medium | introduced | docs/reports.md:5 | the page lists every report, but not the new \`csv_export\` | add a line | fixed |"
  note "3 Review" FAIL "round 1: REVIEW FINDINGS (0 confirmed, 0 plausible, 2 fixed); fixes committed as $(short "$a2")" "$a2" 09:11
  tests 2 "$a2" 09:12
  report A 2 main "$a2" 3 24 "" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 2)" "$a2" 09:15
  ship 2 "$a2" 09:17 09:18
  state A "Export entries as CSV" "7 Done" "$a2" 2 SHIPPED 09:02 09:18 A-export-entries-as-csv main < /dev/null
fi

note "0 Prepare" PASS "worktree added at $(short "$base") from main; no declared dependencies" "$base" 09:03
note "1 Implement" PASS "$b1; python3 -m unittest tests.test_bank: Ran 1 test, OK" "$b1" 09:05
tests 2 "$b1" 09:06
if [ -n "$clean" ]; then
  report B 1 main "$b1" 2 26 ", --fix" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 1)" "$b1" 09:09
  ship 2 "$b1" 09:14 09:15
  state B "Import a bank statement" "7 Done" "$b1" 1 SHIPPED 09:02 09:15 B-import-a-bank-statement main < /dev/null
else
  report B 1 main "$b1" 2 26 ", --fix" "REVIEW FINDINGS (0 confirmed, 0 plausible, 2 fixed)" \
    "| 1 | CONFIRMED | medium | introduced | ledger/bank.py:6 | \`open(path)\` $encoding read as \"CafÃ©\" where the default is Latin-1 | \`encoding=\"utf-8\"\` | fixed |" \
    "| 2 | CONFIRMED | low | introduced | ledger/bank.py:1 | the docstring says \"statment\" | \"statement\" | fixed |"
  note "3 Review" FAIL "round 1: REVIEW FINDINGS (0 confirmed, 0 plausible, 2 fixed); fixes committed as $(short "$b2")" "$b2" 09:10
  tests 2 "$b2" 09:13
  report B 2 main "$b2" 2 26 "" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 2)" "$b2" 09:16
  ship 2 "$b2" 09:19 09:20
  state B "Import a bank statement" "7 Done" "$b2" 2 SHIPPED 09:02 09:20 B-import-a-bank-statement main < /dev/null
fi

parent=${a2:-$a1}
note "0 Prepare" PASS "worktree added at $(short "$parent") from A-export-entries-as-csv; no declared dependencies" "$parent" 09:21
note "1 Implement" PASS "$c1; python3 -m unittest tests.test_monthly: Ran 1 test, OK" "$c1" 09:24
tests 3 "$c1" 09:25
if [ -n "$clean" ]; then
  report C 1 "$(short "$parent")" "$c1" 3 30 ", --fix" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 1)" "$c1" 09:28
  ship 3 "$c1" 09:30 09:31
  state C "Monthly report" "7 Done" "$c1" 1 SHIPPED 09:20 09:31 C-monthly-report "A-export-entries-as-csv at $parent" < /dev/null
else
  report C 1 "$(short "$parent")" "$c1" 2 29 ", --fix" "REVIEW FINDINGS (0 confirmed, 0 plausible, 2 fixed)" \
    "| 1 | CONFIRMED | medium | introduced | ledger/reports/monthly.py:11 | \`path.write_text(old + new)\` names no encoding, so a kept line with an \"é\" comes out differently on another machine | \`encoding=\"utf-8\"\` | fixed |" \
    "| 2 | CONFIRMED | medium | introduced | docs/reports.md:6 | \`monthly\` is missing from the list of reports | add a line | fixed |"
  note "3 Review" FAIL "round 1: REVIEW FINDINGS (0 confirmed, 0 plausible, 2 fixed); fixes committed as $(short "$c2")" "$c2" 09:29
  tests 3 "$c2" 09:30
  report C 2 "$(short "$parent")" "$c2" 3 30 "" "REVIEW FINDINGS (1 confirmed, 0 plausible, 0 fixed)" \
    "| 1 | CONFIRMED | medium | introduced | ledger/reports/monthly.py:9 | the old lines are still read by \`path.read_text()\` with the default encoding, so an \"é\" in them is damaged when the file is written again | \`encoding=\"utf-8\"\` | open |"
  note "3 Review" FAIL "round 2: REVIEW FINDINGS (1 confirmed, 0 plausible, 0 fixed)" "$c2" 09:33
  tests 3 "$c3" 09:36
  report C 3 "$(short "$parent")" "$c3" 3 30 "" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 3)" "$c3" 09:39
  ship 3 "$c3" 09:41 09:42
  state C "Monthly report" "7 Done" "$c3" 3 SHIPPED 09:20 09:42 C-monthly-report "A-export-entries-as-csv at $parent" < /dev/null
  mkdir -p C/fix-1
  cat > C/fix-1/TASKS.md <<MD
# Read the old lines of the monthly report as UTF-8

2026-03-02. Source: finding 1 of $run/C/review-2.md.

Repository: $run/wt/C-ledger
Checks: \`python3 -m unittest\`
Each task is one commit with the message \`C: <summary>\`.

## Tasks

- [x] 1. [small] Name the encoding when the old lines are read
  - Files: \`ledger/reports/monthly.py\`
  - Verify: \`python3 -m unittest\` exits 0
  - Severity: medium
MD
  cat > C/fix-1/.tasks-state.md <<MD
# Task run

Source: $run/C/fix-1/TASKS.md
Started: 2026-03-02 09:34
Repository: $run/wt/C-ledger at $c2

## Progress

| # | Task | Status | Commit | Completed |
|---|---|---|---|---|
| 1 | Name the encoding when the old lines are read | DONE | $(short "$c3") | 2026-03-02 09:35 |

## Log

- 1 DONE $(short "$c3"): python3 -m unittest: Ran 3 tests, OK
MD
fi

note "0 Prepare" PASS "worktree added at $(short "$base") from main; no declared dependencies" "$base" 09:04
if [ -n "$clean" ]; then
  note "1 Implement" PASS "$d1; python3 -m unittest: Ran 1 test, OK" "$d1" 09:07
  tests 1 "$d1" 09:08
  report D 1 main "$d1" 1 2 ", --fix" "REVIEW PASS"
  note "3 Review" PASS "REVIEW PASS (round 1)" "$d1" 09:11
  ship 1 "$d1" 09:16 09:17
  state D "Report in the reporting currency" "7 Done" "$d1" 1 SHIPPED 09:02 09:17 D-report-in-the-reporting-currency main < /dev/null
else
  state D "Report in the reporting currency" "1 Implement" "$d1" 0 PARKED 09:02 09:09 D-report-in-the-reporting-currency main <<'MD'

## Question
Kind: question
Text: The unit asks for "the reporting currency" behind each amount. Neither the unit nor the project says which one that is: README.md, docs/reports.md and the code name no currency at all.
Options: EUR; USD; read it from a setting
Recommendation: none, because only the owner of the books knows it
Answer:
MD
fi

row() { # unit, base, stage, status, branch, round, dispatch, updated
  printf '| %s | ledger | none | %s | %s | %s | %s | - | %s | fixture-%s | 2026-03-02T%s:00Z | start | ERROR 0/2, poll timeout 0/2, base-moved 0/1 | none | 2026-03-02T%s:00Z |\n' \
    "$1" "$2" "$3" "$4" "$5" "$6" "$1" "$7" "$8"
}
{
  printf '# Loop state\n\nSource: %s\nProfile: %s\nSwitches: ship=local, merge=none\nNotes: none\nRun folder: %s\nApproved at: 2026-03-02T09:02:00Z\n' "$top/exports.md" "$profile" "$run"
  printf '\nLaunch answers:\n\n```text\nAt: 2026-03-02T09:02:00Z\nQ1: fixed: ship=local\nQ2: Approve\n```\n\n'
  printf '| Unit | Lane | Blockers | Base | Stage | Status | Branch | MR/PR | Round | Worker | Dispatch | Entry | Retries | Last error | Updated |\n'
  printf '|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n'
  if [ -n "$clean" ]; then
    row A main "7 Done" SHIPPED A-export-entries-as-csv 1 09:02 09:14
    row B main "7 Done" SHIPPED B-import-a-bank-statement 1 09:02 09:16
    row C A-export-entries-as-csv "7 Done" SHIPPED C-monthly-report 1 09:20 09:32
    row D main "7 Done" SHIPPED D-report-in-the-reporting-currency 1 09:02 09:18
  else
    row A main "7 Done" SHIPPED A-export-entries-as-csv 2 09:02 09:19
    row B main "7 Done" SHIPPED B-import-a-bank-statement 2 09:02 09:21
    row C A-export-entries-as-csv "7 Done" SHIPPED C-monthly-report 3 09:20 09:43
    row D main "1 Implement" PARKED D-report-in-the-reporting-currency 0 09:02 09:44
  fi
  printf '\n## Approved writes\n\nApproved at 2026-03-02T09:02:00Z; ship=local; merge set: none\nEvery level:\n- files under `<run folder>`\n'
  printf '\n## Decisions\n| # | Question | Options | Chosen | Why |\n|---|---|---|---|---|\n'
} > .loop-state.md

echo "$repo"
echo "$run"
