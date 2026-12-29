# How to use it

The skills cover the way from an idea to a merged change. Take the one you need, or let `coder-loop` go the whole way.

- [The way from idea to merge](#the-way-from-idea-to-merge)
- [Recipes for everyday work](#recipes-for-everyday-work)
- [Handing over a batch, step by step](#handing-over-a-batch-step-by-step)
- [What to write, so that it goes well](#what-to-write-so-that-it-goes-well)
- [Habits that help](#habits-that-help)

Every argument of every skill is in [skills.md](skills.md).

## The way from idea to merge

![Four starting points lead to work by hand or to the loop, and both end in a pull request or a merge.](diagrams/usage-1-idea-to-merge.svg)

You can begin anywhere. A small change needs no specification, and a good issue can go to the loop as it is.

## Recipes for everyday work

**Before you commit.** Find the bugs first, then see it work:

```text
/sergios-tech:coder-review --fix
/sergios-tech:coder-verify the export also works for an empty list
```

**Before you open a pull request.** Make one clean commit on top of the current main branch:

```text
/sergios-tech:coder-review --fix --intent "members can export their loans as CSV"
/sergios-tech:coder-ship-check
/sergios-tech:coder-commit
```

`coder-ship-check` may edit code to simplify it. If it does so more than a little, review once more.

**Something is broken, and nobody knows why.** Give it the command that fails, or the symptom:

```text
/sergios-tech:coder-debug "npm test -- cart fails about once in ten runs" --fix
```

It shows the problem with a command, proves the cause on a copy, repairs it and leaves a test. Without `--fix` it only explains.

**Code without tests.** It breaks the code on purpose to show that each new test can fail:

```text
/sergios-tech:coder-tests src/billing/invoice.ts
```

**A review with many comments.** Turn them into a list and have it worked through, one commit for each:

```text
/sergios-tech:coder-tasks <the findings, or a file with them>
/sergios-tech:coder-run-tasks
```

**A project you have taken over.** What is wrong in it, and where does its shape slow every change down?

```text
/sergios-tech:coder-deep-review src/billing --min medium
/sergios-tech:coder-architecture
```

**A pile of new issues.** `--drafts` posts nothing:

```text
/sergios-tech:coder-triage --new --drafts
```

## Handing over a batch, step by step

### 1. Say what you want

```text
/sergios-tech:coder-spec let members export their loans as CSV
```

It reads the project, asks what the project can't answer, and writes a `SPEC.md` with numbered criteria. Read those: everything that follows is measured by them.

### 2. Cut it into units

```text
/sergios-tech:coder-plan <the SPEC.md>
```

A unit is a piece that can be reviewed and merged alone. The `PLAN.md` says what each unit waits for. You can also leave this step out: given a specification, the loop has the plan written itself.

### 3. Look at the launch sheet

```text
/sergios-tech:coder-loop <the PLAN.md> ship=pr dry-run
```

Any of these can be the source:

| Source | Example |
|---|---|
| a plan, a specification or a task list | `docs/PLAN.md` |
| GitHub issues, by number, label or milestone | `gh:acme/shop 12 14`, `gh:acme/shop label:ready` |
| Jira tickets, by query, range, epic or list | `jira:KEY-3..KEY-9` |

Look at these parts of the sheet:

- **Units** and **Not ready:** is something missing, and why?
- **Order:** units that touch the same files go last.
- **Assumed criteria:** results that the loop would add to a vague unit.
- **Stages:** the checks it found, and the steps that only your CI runs.
- **Writes:** every kind of command that changes something.
- **Criteria met only in part:** what happens to such a unit before a merge.
- **Steps that can't be undone:** such as deleting data. Your approval covers exactly these.

### 4. Approve

Start it without `dry-run`. It asks how far to go, unless you gave `ship=`, and then for your approval:

- **Approve** starts the run.
- **Revise** takes a change in your words, such as "split B: parser first, then the command line" or "B: an empty file is an error". You see the new sheet.
- **Cancel** ends it. Nothing was written outside the run folder.

### 5. Leave it alone, or don't

| You want to | Do this |
|---|---|
| see how far it is | open `.loop-state.md` in the run folder: one row for each unit |
| answer a question from another session | `/sergios-tech:coder-loop answer <run folder>` |
| hold it before it pushes or merges | write a `control.md`, see [holding a run](how-the-loop-works.md#holding-a-run) |
| go on after a crash, a cleared context or the next morning | `/sergios-tech:coder-loop resume <run folder>` |
| let a second batch follow | start it with `after=<run folder>` |

### 6. Read the report

It begins with what is blocked on you: open questions, units that stopped and why, and each criterion that was **not met** in full. Then come the pull requests, the follow-ups it noticed but left alone, and the commands that remove the worktrees.

When a unit stopped because of something outside it, repair that and send it on:

```text
/sergios-tech:coder-loop resume <run folder> retry=<unit>
```

### 7. Learn from it

```text
/sergios-tech:coder-retro <run folder>
```

It counts what came back and proposes a few checks or rules, each proven on the mistakes of that run.

## What to write, so that it goes well

The loop builds what the text says. The most useful minute is the one spent on the criteria.

| Instead of | Write |
|---|---|
| Improve the export | An export of 10,000 loans finishes within 5 seconds |
| Handle errors properly | A file without a header row is refused with exit code 2 and the message "no header" |
| Clean up the parser | `parse()` and `parseLine()` share one function for quotes; all existing tests pass |

- **One result for each criterion,** something a person could check from outside.
- **Say what is not included.** Otherwise the worker decides.
- **Name what depends on what:** `Depends: 2` in a list, "blocked by #12" in an issue.
- **Name what can't be undone.** A unit that has to delete data without saying so stops and asks.

A criterion belongs to you: a worker may not reword one to fit what it built. If it can't be met in full, the report says `Not met` with the reason. Before each push the worker compares everything it leaves open with your criteria, also older problems and its own choices, so the pull request says it too. A unit that the run would merge stops first and asks you, also with `recommendations`: repair it, merge it with the remark, or leave it. If you don't answer within 33 minutes, the worker repairs it, once, and the unit goes through review and all checks again. What is still not met then, or can't be repaired, is merged with the remark, and the report says that nobody answered and what was tried. The other units don't wait. Answer with `/sergios-tech:coder-loop answer <run folder>`, or in words in the session that drives the run.

## Habits that help

- **Start small.** `ship=local` first, then `pr`, then `merge`.
- **Commit your own work first.** With the default profile the loop works in worktrees of its own, so your checkout stays as it is, but it starts from the remote's main branch and doesn't see what you haven't pushed.
- **Use `recommendations` when you will be away.** Each question then gets the recommended answer, and all of them are listed in the pull request. What can't be undone and isn't on the launch sheet still waits for you. A criterion met only in part waits 33 minutes before a merge, then it is repaired. If the repair can't close the gap, the unit is merged with the remark `Not met`. To rule out such a merge while you are away, use `ship=pr`.
- **Keep the last line.** Each skill except `coder-loop` ends with a fixed line such as `VERIFY PASS`, so that a script can read it.

Next: [how the loop works](how-the-loop-works.md).
