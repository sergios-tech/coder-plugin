# The format of a SPEC.md

The sections below, in this order. One with nothing to say reads "None", so that a reader knows it was
considered. The length follows the idea: a small one fits on a page.

| Section | What it holds |
|---|---|
| Title and summary | the feature in a few words, then two or three sentences: what it is and for whom |
| Header lines | the date, the source, whether the user was asked, and `Repository:` with its absolute path. Leave the path out of a file that lies inside the repository |
| Problem | who has it and what happens today, as seen in the project, with the place |
| What changes for the user | what they can do afterwards, in their words |
| Acceptance criteria | `AC-1`, `AC-2` and so on, one behaviour each |
| Decisions | what the user or the project has settled, each with who or what settled it, the reason, and what was rejected |
| Assumptions | `A-1` and so on: what was assumed, why, and what changes if it is wrong, with the criteria affected |
| How it will be tested | the existing level at which the criteria are checked, the project's command, and what needs a check by hand. Every criterion is named once |
| Left out | what a reader might expect and will not get |
| Open questions | `Q-1` and so on: the question, why it was not assumed, the recommendation, and the criteria that wait for it |

- A point stands in one section only. An assumption is not repeated under "Decisions".
- Small choices of one kind, such as the wording of messages, are one entry together.
- If the project has no test level that reaches a criterion, say so and give the check by hand.

## Example

`waterlog` is a command that records when houseplants were watered. The input was: "Before a holiday I want
to give my neighbour a list of what to water on which day. Nobody should need to install anything."

```markdown
# Care sheet for a neighbour

`waterlog sheet` prints which plant needs how much water on which day. It is for owners who go away and
hand the list to someone without the program.

2024-05-02. Source: the user's idea in the conversation. Nobody was asked (`--no-questions`).
Repository: /work/waterlog

## Problem

An owner sees the last watering of each plant with `waterlog list` (`waterlog/cli.py:41`). The coming days
have to be worked out by hand from each plant's interval, which only `plants.toml` shows.

## What changes for the user

They run one command before they leave and print its output or send it on.

## Acceptance criteria

- **AC-1** With a fern that takes 200 ml every 3 days and was last watered on 2024-05-01,
  `waterlog sheet --from 2024-05-03 --days 5` prints the lines `2024-05-04 fern 200 ml` and
  `2024-05-07 fern 200 ml` and exits 0.
- **AC-2** With several plants, the lines are in order of date, then of name.
- **AC-3** Without `--from`, the first day is today.
- **AC-4** When no plant needs water in that time, it prints `nothing to water` and exits 0.
- **AC-5** `--days 0`, `--days 61` and a call without `--days` each print `error: --days must be 1 to 60` to
  standard error and exit 2.
- **AC-6** A cactus without an interval gets no line with a date. `no interval: cactus` follows the dates.
- **AC-7** (waits for Q-1) When the fern has notes, their text is not on the sheet, and its last line is
  `notes left out: fern`.
- **AC-8** `waterlog list` prints the same as before for the same `plants.toml`.
- **AC-9** The "Commands" section of `README.md` shows `waterlog sheet` with an example of its output.

## Decisions

- **It prints to standard output.** Every command here does, and the shell can redirect it. Rejected: an
  option for an output file.
- **Errors** start with `error:` and exit 2, as in `waterlog/cli.py:18`.
- **"Sheet" is the word for the list.** The code uses "schedule" for the interval of a single plant.

## Assumptions

- **A-1** The longest sheet covers 60 days, because intervals change with the season. If that is wrong, only
  the number in AC-5 changes.
- **A-2** `--days` has to be given, because no length of absence is usual. If a default is wanted, the last
  case of AC-5 changes.

## How it will be tested

- `pytest tests/test_cli.py`, which runs the commands on a temporary `plants.toml`: AC-1 to AC-8.
- By hand: run the example in `README.md` and compare its output (AC-9).

## Left out

- Sending the sheet by mail.
- Marking a plant as watered from the sheet.

## Open questions

- **Q-1** Should the sheet show a plant's notes? Not assumed, because notes are private text and may hold a
  door code. Recommended: leave them out and name the plants that have some. AC-7 waits for it.
```
