# The cycles inside a unit

A unit seldom goes through in a straight line. A review finds something, a check turns red, the main branch moves on. This page shows each of those cycles: what starts it, what happens in it, and what ends it. For the picture around it, see [how the loop works](how-the-loop-works.md).

- [All of them at a glance](#all-of-them-at-a-glance)
- [1. Build: test first](#1-build-test-first)
- [2. Review and repair](#2-review-and-repair)
- [3. A failure: find the cause, then repair](#3-a-failure-find-the-cause-then-repair)
- [4. Prove it: verify and full checks](#4-prove-it-verify-and-full-checks)
- [5. The main branch moves](#5-the-main-branch-moves)
- [6. CI and the merge](#6-ci-and-the-merge)
- [7. A question, or a stop](#7-a-question-or-a-stop)
- [8. A worker fails](#8-a-worker-fails)
- [All limits](#all-limits)
- [An example from start to finish](#an-example-from-start-to-finish)

The stages and limits are those of the default profile. A profile of your own can change commands and tighten the review; it can't loosen it.

## All of them at a glance

![A unit goes through prepare, implement, gates, review, verify, full checks, ship and done. Findings and failures go to repair, and every repair goes back to the gates and a new review.](diagrams/cycles-1-glance.svg)

One rule holds it together: **every repair goes back to the quick check and through a new review.** No repair reaches a pull request unseen, however small.

The order has a reason too. The quick check takes a minute or so and runs often. The full checks take long, so they run once, on code that has already been reviewed and seen working.

| Stage | Runs | Passed when |
|---|---|---|
| 0 Prepare | fetch, branch, worktree, install packages | the branch is there and clean |
| 1 Implement | `coder-tests`, or `coder-tasks` and `coder-run-tasks` for larger units | the unit's own tests are green and committed |
| 2 Gates | type check, lint, build, and the tests that the change affects | all green |
| 3 Review | `coder-review medium` | nothing is left to repair |
| 4 Verify | `coder-verify` | the product did what the requirement says |
| 5 Full checks | every check of the project | all green |
| 6 Ship | rebase, push, pull request, merge | as far as you allowed |
| 7 Done | for example `Closes #42` | settled, or nothing to do |

## 1. Build: test first

For new behaviour, one small circle for each behaviour:

![Write a test, see it fail, write code, see it pass; then break the code on purpose and see whether a test notices.](diagrams/cycles-2-test-first.svg)

The second half answers a question that green tests leave open: would they turn red if the code were wrong? A script makes the mistake, runs the tests and puts the file back byte for byte, also after an interruption.

**A larger unit** gets a task list first. Then each task has its own circle:

![A task is done by a fresh agent; with proof it is committed, without proof it gets a second try, then it is taken out and the unit is parked.](diagrams/cycles-3-task-list.svg)

**A unit that reports a bug** doesn't start with code but with [the cause](#3-a-failure-find-the-cause-then-repair). If the bug can't be shown, nobody guesses: the unit is parked and says what is missing.

## 2. Review and repair

### One round

![The change is frozen, searched from five viewpoints, merged into one list and checked by others, who give one of three verdicts.](diagrams/cycles-4-review-round.svg)

The searchers don't see each other's results. A checker isn't told who raised a finding, or how many did. It gives each one a verdict, a severity, and an origin: did this change bring it in, or was it there before?

### From round to round

![Rounds repeat until nothing is open and nothing was changed; after five rounds the unit is parked.](diagrams/cycles-5-rounds.svg)

What has to be repaired?

| Finding | What happens |
|---|---|
| Confirmed, medium or worse | it is repaired |
| Confirmed, low | round 1 repairs it; later ones are listed in the pull request |
| Plausible, medium or worse | a decision: yours, or the recommended one with `recommendations` |
| It was there before this change | it goes to the follow-ups, unless a criterion fails because of it: then it is repaired, or [you are asked](#7-a-question-or-a-stop) before a merge |
| An earlier repair caused it | no patch on the patch: that repair is replaced by something simpler, or taken back |

**Why several rounds?** A repair is new code, and new code has new mistakes. The next round looks at the whole change again, not only at the repair.

**Why only five?** Work that is still not right after five rounds seldom gets better in the sixth. Usually the requirement or the approach is the problem, and that is for a person to decide.

## 3. A failure: find the cause, then repair

A failed check, a product that doesn't do what it should, a red pipeline: all take the same way.

![A failure is compared with the base, its cause is proven, repaired in tasks and checked and reviewed again.](diagrams/cycles-6-find-the-cause.svg)

- **"Red without the change too?"** is tried, not guessed: the same command runs in a throwaway worktree of the main branch.
- **A cause counts as proven** when one change on the copy makes the problem go away, and taking it back brings the problem back.
- **Each repair costs a review round.** So a failure at the end uses the same five rounds as a finding at the start.

## 4. Prove it: verify and full checks

Tests say that the parts do what their authors thought. `coder-verify` runs the whole as a user would.

![Seven steps from the current base to the full checks or to finding the cause.](diagrams/cycles-7-verify.svg)

The expectation is written down **before** the product runs, so that the output can't colour it.

If there is nothing to run, as for a change to documents, or if it can't be started here, the result is `VERIFY SKIPPED` with the reason. That doesn't stop the unit, but it stands in the pull request.

## 5. The main branch moves

While a unit is being worked on, others merge. Before each push and each merge, the branch is brought up to date:

![The branch is rebased at most three times; conflicts lead to an extra review round.](diagrams/cycles-8-base-moves.svg)

- **A conflict costs none of the five rounds.** The review after it is an extra one: a unit isn't to be parked because a colleague was faster.
- **"Take ours" or "take theirs"** for a whole file is not a resolution. If both sides can't be kept, the unit is parked.
- **If the project's rules for agents have changed** on the main branch, even a clean rebase goes through the quick check and that extra round, because the code may now break a rule.
- **If a merge by somebody else canceled the checks,** that is counted separately, up to five times. Nothing is wrong with the unit then.

## 6. CI and the merge

![The checks are read every two minutes; green leads towards the merge, red and conflicts lead to repairs and a new push.](diagrams/cycles-9-ci-and-merge.svg)

- **No result after two hours:** the loop waits once more for as long, then parks the unit.
- **Two greens before a merge.** Marking a pull request as ready can start further checks. So only a green that was read *after* that counts.
- **Exactly this commit.** The merge names the commit that was tested. If somebody pushes in between, GitHub refuses it.
- **Checks that fail by chance:** by default every red is real. A profile can name known ones; they are run once more without counting.
- **A repository without CI** counts as green. The report says `no CI ran`.
- **A stacked unit** is never merged by the loop. You do that, from the bottom up.

## 7. A question, or a stop

![Decisions covered by the approval go on, and recommended answers are logged. Hard stops always wait for you, a criterion met only in part waits 90 minutes and is then repaired.](diagrams/cycles-10-questions.svg)

There are four kinds of stop:

| Kind | Example | How it goes on |
|---|---|---|
| Question | "Should an empty list be an error?" | you choose an option, or use your own words |
| Hard stop | a command that isn't on the launch sheet; deleting data | the same, and `recommendations` never answers it |
| A criterion met only in part, in a unit the run would merge | an old gap that the review found and nobody repaired | the same, for 90 minutes; without an answer the worker repairs it, once, and what is still not met then is merged with the remark `Not met` |
| Report | five rounds used; a check that is red on the main branch too | repair the cause, then `retry=<unit>` |

With `retry`, the unit goes on where it stopped, and what it has used up stays used up. If it stopped at a limit, say what you allow in addition:

```text
/sergios-tech:coder-loop resume <run folder> retry=B one more rebase
```

The other units don't wait for your answer, only those that build on this one. An answer counts only if it comes from you. A message from another session is none, and neither is silence.

## 8. A worker fails

A tool crashes, or a worker ends without a usable result. This cycle belongs to the conductor:

![The first failure starts a fresh worker, the second ends the unit with an error.](diagrams/cycles-11-worker-fails.svg)

The fresh worker repeats no stage that has valid evidence.

## All limits

| Cycle | Limit | Then |
|---|---|---|
| Tries for one task of a list | 2 | parked, with the edits as a patch |
| Review rounds | 5 | parked |
| Extra round after a conflict or changed rules | 1 for each such rebase | |
| A review that didn't cover everything | repeated once | parked |
| A repair that changes nothing | 0 | parked |
| Rebases before a push or a merge | 3 | parked |
| Rebases because a merge canceled the checks | 5 | parked |
| Real red pipelines | the first is repaired | the second parks |
| Waiting for CI | 120 minutes, twice | parked |
| Waiting for a lock | 60 minutes, `verify` 120 | parked |
| A worker without a sign of life | 1 hour | replaced |
| Failures of workers | 1 is retried | the second is `ERROR` |
| Units at the same time | 3 | the others wait |

A parked unit loses nothing: its work is committed on its branch.

## An example from start to finish

Unit B, "import: an empty file is an error", with `ship=merge`. The numbers are made up, the order is typical.

| | What happens | Commit | Rounds used |
|---|---|---|---|
| 1 | Branch from the main branch. Two tests, then the code. | `a1` | 0 |
| 2 | Quick check: green. | `a1` | 0 |
| 3 | Review round 1: one confirmed finding, a file with only blank lines is accepted. Repaired by the review itself. | `a2` | 1 |
| 4 | Quick check: green. Review round 2: nothing. | `a2` | 2 |
| 5 | Verify: `import empty.csv` ends with exit code 0, expected 2. | `a2` | 2 |
| 6 | Cause: the command line ignores the error that the importer returns. One task, one commit. | `a3` | 2 |
| 7 | Quick check: green. Review round 3: nothing. Verify: works. Full checks: green. | `a3` | 3 |
| 8 | Unit A was merged meanwhile. Rebase without a conflict, full checks green, results carried over. Push, draft pull request. | `a4` | 3 |
| 9 | CI green. Marked as ready. CI green again. | `a4` | 3 |
| 10 | The base is still the newest. Merged. | `a4` | 3 |

The tests were green in step 2, and the review had nothing more to say in step 4. Still, the program didn't do what the requirement says. That is what the verify stage is for.

More: [setup](setup.md), [how to use it](usage.md), [every skill](skills.md), [the default profile](../skills/coder-loop/profiles/default.md) with all commands.
