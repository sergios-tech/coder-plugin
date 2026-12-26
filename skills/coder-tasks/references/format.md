# The format of a TASKS.md

```markdown
# <What this list achieves>

<Date>. <One line: where the work comes from, with the path or link of the source.>

Repository: <absolute path>
Checks: `<command that builds or type-checks>`, `<command that runs the tests>`

## Blocked on you

- <question or missing approval>. Recommended: <answer>, because <reason>. Waits for it: <what is not in the list>

## Tasks

- [ ] 1. [small] Add `sub` to the calc package
  - Files: `calc/__init__.py`, `test_calc.py`
  - Do: add `sub(a, b)`, which returns `a - b`, beside `add`. Test first: `sub(5, 3) == 2` and a negative result.
  - Verify: `python3 -m unittest test_calc.SubTest` passes
  - Covers: AC-2

## Coverage

| Demand | What it asks | Tasks |
|---|---|---|
| AC-2 | `calc sub 5 3` prints `2` and exits 0 | 1, 3 |
| AC-3 | large results are rounded | blocked |
```

## Header

- **Repository:** one line per repository. File paths in the tasks are relative to it. With several, each
  task starts with the repository's name in brackets, such as `[backend]`. Work outside a repository gets
  `Folder:` instead.
- **Checks:** only commands you found in the project.
- A caller may give further header lines, such as a commit message format. Copy them.
- Leave out "Blocked on you" when nothing is blocked, and "Coverage" when there are no numbered demands.

## Tasks

A task is one line at the start of a line, `- [ ] <number>. <subject>`, and its fields indented below it.
Numbers start at 1, rise, and are never reused.

| Field | When | What it holds |
|---|---|---|
| `Files:` | known before the work | each file to change or create |
| `Where:` | findings | `path:line`, or the exact place |
| `Problem:` | findings | what happens, what should happen, and the harm |
| `Evidence:` | findings | the error, output or line, word for word; for an unconfirmed one, what was checked |
| `Do:` | always | the work, with every value, name and limit it needs |
| `Verify:` | always | the command that fails now and passes afterwards, or one exact manual check |
| `Done when:` | when Verify alone does not tell | the result that can be seen, and any file the task must leave |
| `Depends:` | when it needs earlier tasks | their numbers: `1, 3` |
| `Covers:` | when there are numbered demands | their ids: `AC-1, R-2` |
| `Severity:` | findings | `critical`, `high`, `medium` or `low` |
| `Skills:` | when a project skill governs the work | its name. The agent that does the task can't load skills, so the runner looks up the file |
| `Approved:` | the user approved the step in this conversation | the date and what exactly was approved |

The order is the order of the work: a task depends only on earlier ones.

## Tags

Between the number and the subject. Most tasks have none. The runner also reads these four at the end of
the line.

| Tag | Meaning |
|---|---|
| `[approval]` | changes a schema, migrates or deletes data, or removes files or features. The runner asks the user first, unless the task has an `Approved:` line |
| `[hard]` | needs judgement: a design, a tricky failure, several systems at once. Runs on a stronger model |
| `[small]` | one or two files, an exact proof, and nothing left to choose. Runs on a cheaper model |
| `[parallel]` | shares no file and no running service with its `[parallel]` neighbours |

`[hard]` and `[approval]` are never `[small]`. When in doubt, use no tag.

## Coverage

One row per demand, in the order of the source. The table and the `Covers:` lines say the same thing from
both sides. A row lists the tasks whose proof would fail if the demand were not met. A demand whose tasks
wait for an answer has `blocked` there, and "Blocked on you" names it.
