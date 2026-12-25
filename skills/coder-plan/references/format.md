# The format of a PLAN.md

`coder-loop` reads the units from this file, and `scripts/check-plan.sh` checks it. Keep the labels as they
are. Everything about the whole plan stands before the first unit, because a unit's text ends at the next
heading. After the first unit there are only unit headings, and none inside a unit.

## Before the units

| Part | What it holds |
|---|---|
| Title and summary | what the plan achieves, then one or two sentences |
| Date line | the date and whether the user was asked |
| `Source:` | its path or link; for an idea, its text |
| `Repository:` | the absolute path, or only the name if the plan lies inside the repository. Several repositories get a line each |
| `Checks:` | the project's own commands to build and to test, as found |
| `## Settled` | only if the user answered questions: each with the answer, the date and the units it shaped |
| `## Open decisions` | `D-1` and so on, each with `Options:`, `Recommended:` with the reason, and `Units:`, those that wait for it. One from the specification names its number there |
| `## Assumptions` | `P-1` and so on: what was taken as given, and what changes if it is wrong |
| `## Coverage` | one row per demand in the order of the source: its id, what it asks, the units. A demand that waits has its decision in brackets: `C (D-1)` |

"Open decisions" and "Assumptions" read "None" when there are none.

## A unit

The heading is `## Unit <id>: <title>`. Ids are `A`, `B`, `C` in the order in which one person would work. The
id becomes the name of a folder and a branch.

| Field | When | What it holds |
|---|---|---|
| `Depends:` | always, first | the ids alone, `A, C`, or `none` |
| `Repository:` | with several repositories | the one that this unit changes |
| `Files:` | always | each file, new ones marked `(new)`. For a change that spreads, also the search that finds them, because more may be added before the work starts |
| `Delivers:` | always | what works afterwards that does not work today, and what to build on |
| `Covers:` | always | one line `- **<id>** <text>` per demand, word for word. For a part: `- **AC-1** (here: the uses in "billing") <text>` |
| `Decision:` | it waits for one | its number and the answer the unit is written for |
| `Shared:` | another unit uses it | each name with its place, signature or format, and the unit. The unit that makes it and the one that uses it say the same |
| `Steps:` | only if another order would fail | a numbered list. The loop gives a unit with four or more steps a task list of its own |
| `Can't be undone:` | it has such a step | the step, and what is lost |
| `Done when:` | always | the check that fails today, with its result afterwards, and the test command |

## Example

`toolshed` is a command for a club that lends tools. The source was a specification with an open question.

````markdown
# Late tools and old loans

The person at the desk sees which tools are late and can print a letter for each member who has one.

2024-05-02. Nobody was asked (`--no-questions`).

Source: /work/specs/late-tools/SPEC.md

Repository: /work/toolshed

Checks: `python3 -m pytest`

## Open decisions

- **D-1** What happens to loans that ended more than a year ago? (Q-1 of the specification)
  - Options: delete them, and nobody can look up who had a tool; or keep them, and the file grows.
  - Recommended: delete them, because the club's rules promise it (`docs/rules.md:12`).
  - Units: C

## Assumptions

- **P-1** Only `toolshed` reads `loans.csv`. If another program does, C has to wait until that one is changed.

## Coverage

| Demand | What it asks | Units |
|---|---|---|
| AC-1 | `late` lists the late loans | A |
| AC-2 | `letters` writes one file per member | B |
| AC-3 | `tidy` deletes loans that ended a year ago | C (D-1) |
| R-1 | `README.md` shows each command | A, B, C |

## Unit A: List the late loans

Depends: none

Files: `toolshed/late.py` (new), `toolshed/cli.py`, `tests/test_late.py` (new), `README.md`

Delivers: the command `toolshed late`. Loans are read with `read_loans()` (`toolshed/store.py:22`).

Covers:

- **AC-1** With a drill due on 2024-05-01, `toolshed late --on 2024-05-02` prints `2024-05-01 drill Mira` and
  exits 0.
- **R-1** (here: `late`) `README.md` shows each command with an example.

Shared: `late_loans(day)` in `toolshed/late.py`, a list of `Loan`, oldest due date first. B uses it.

Done when: `python3 -m pytest tests/test_late.py` passes. Today the file does not exist, and `toolshed late`
prints `unknown command`.

## Unit B: Write a letter for each late member

Depends: A

Files: `toolshed/letters.py` (new), `toolshed/cli.py`, `tests/test_letters.py` (new), `README.md`

Delivers: the command `toolshed letters`, which builds on the list of unit A.

Covers:

- **AC-2** `toolshed letters <folder>` writes `<member>.txt` for each member with a late tool, and prints how
  many it wrote.
- **R-1** (here: `letters`) `README.md` shows each command with an example.

Shared: `late_loans(day)` in `toolshed/late.py`, a list of `Loan`, oldest due date first. A makes it.

Done when: `python3 -m pytest tests/test_letters.py` passes. Today the file does not exist, and
`toolshed letters` prints `unknown command`.

## Unit C: Delete loans that ended a year ago

Depends: none

Files: `toolshed/tidy.py` (new), `toolshed/cli.py`, `tests/test_tidy.py` (new), `README.md`

Delivers: the command `toolshed tidy`. `toolshed/cli.py` and `README.md` have the commands in alphabetical
order, so this one does not meet `late` there.

Covers:

- **AC-3** (waits for Q-1) `toolshed tidy --on 2024-05-02` removes from `loans.csv` each loan that ended before
  2023-05-02, leaves the others as they are, and prints `removed 1`.
- **R-1** (here: `tidy`) `README.md` shows each command with an example.

Decision: D-1, written for the recommended answer: such loans are deleted.

Can't be undone: `tidy` deletes loans from `loans.csv`. Who had a tool more than a year ago is lost.

Done when: `python3 -m pytest tests/test_tidy.py` passes. Today the file does not exist, and `toolshed tidy`
prints `unknown command`.
````
