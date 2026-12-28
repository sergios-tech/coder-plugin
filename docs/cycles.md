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

```mermaid
flowchart TD
    p["0 Prepare<br/>branch and worktree"] --> i["1 Implement<br/>test first"]
    i --> g["2 Gates<br/>quick check"]
    g --> r["3 Review"]
    r -- "something to repair" --> fix["Repair"]
    fix --> g
    r -- "nothing left" --> v["4 Verify<br/>run the product"]
    v -- "doesn't work" --> why["Find the cause"]
    v -- "works" --> f["5 Full checks"]
    f -- "red" --> why
    f -- "green" --> s["6 Ship<br/>onto the current base,<br/>then push"]
    s --> ci{"CI"}
    ci -- "red" --> why
    ci -- "main branch moved" --> s
    ci -- "green" --> m["Merge,<br/>if you allowed it"]
    m --> d["7 Done<br/>settle the issue"]
    why --> fix
```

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

```mermaid
flowchart TD
    a["Write one test"] --> b["Run it:<br/>it must fail"]
    b --> c["Write just enough<br/>code"]
    c --> d["Run it:<br/>it passes"]
    d --> e{"More<br/>behaviour?"}
    e -- "yes" --> a
    e -- "no" --> f["Put a small mistake<br/>into the code"]
    f --> g{"Does a test<br/>notice?"}
    g -- "no" --> h["Improve the test"] --> f
    g -- "yes" --> i(["Code back as it was,<br/>commit"])
```

The second half answers a question that green tests leave open: would they turn red if the code were wrong? A script makes the mistake, runs the tests and puts the file back byte for byte, also after an interruption.

**A larger unit** gets a task list first. Then each task has its own circle:

```mermaid
flowchart TD
    t["Next task"] --> x["A fresh agent<br/>does it"]
    x --> y{"Is the proof<br/>there?"}
    y -- "yes" --> z["One commit"] --> t
    y -- "no, first time" --> x
    y -- "no, second time" --> q["Take the edits out,<br/>keep them as a patch"]
    q --> park(["The unit is parked"])
```

**A unit that reports a bug** doesn't start with code but with [the cause](#3-a-failure-find-the-cause-then-repair). If the bug can't be shown, nobody guesses: the unit is parked and says what is missing.

## 2. Review and repair

### One round

```mermaid
flowchart TD
    fr["Freeze the change<br/>everybody sees the same code"] --> s1["New code"]
    fr --> s2["Lost guarantees"]
    fr --> s3["Connected code"]
    fr --> s4["Security"]
    fr --> s5["Project rules<br/>and intent"]
    s1 --> m["One list,<br/>duplicates joined"]
    s2 --> m
    s3 --> m
    s4 --> m
    s5 --> m
    m --> c["Checkers try to disprove<br/>each finding"]
    c --> x1["CONFIRMED<br/>shown step by step"]
    c --> x2["PLAUSIBLE<br/>one step unproven"]
    c --> x3["REJECTED<br/>disproved, with the line"]
```

The searchers don't see each other's results. A checker isn't told who raised a finding, or how many did. It gives each one a verdict, a severity, and an origin: did this change bring it in, or was it there before?

### From round to round

```mermaid
flowchart TD
    r1["Round 1, with --fix<br/>repairs what is confirmed"] --> op{"Anything open that<br/>must be repaired?"}
    op -- "no" --> ch{"Did this round<br/>change code?"}
    ch -- "no" --> done(["On to Verify"])
    ch -- "yes" --> qc["Quick check"]
    op -- "yes" --> lim{"Five rounds<br/>used?"}
    lim -- "yes" --> park(["Parked: review<br/>rounds exhausted"])
    lim -- "no" --> rep["Repair it:<br/>a task list, one commit each"]
    rep --> qc
    qc --> next["Next round, without --fix<br/>looks at the whole change again"]
    next --> op
```

What has to be repaired?

| Finding | What happens |
|---|---|
| Confirmed, medium or worse | it is repaired |
| Confirmed, low | round 1 repairs it; later ones are listed in the pull request |
| Plausible, medium or worse | a decision: yours, or the recommended one with `recommendations` |
| It was there before this change | it goes to the follow-ups, unless a criterion fails because of it |
| An earlier repair caused it | no patch on the patch: that repair is replaced by something simpler, or taken back |

**Why several rounds?** A repair is new code, and new code has new mistakes. The next round looks at the whole change again, not only at the repair.

**Why only five?** Work that is still not right after five rounds seldom gets better in the sixth. Usually the requirement or the approach is the problem, and that is for a person to decide.

## 3. A failure: find the cause, then repair

A failed check, a product that doesn't do what it should, a red pipeline: all take the same way.

```mermaid
flowchart TD
    f["Something failed"] --> b{"A check of the project:<br/>red without<br/>the change too?"}
    b -- "yes" --> p1(["Parked: not this<br/>unit's work"])
    b -- "no" --> o{"Does the message<br/>name the cause?"}
    o -- "yes, such as a<br/>missing import" --> t
    o -- "no" --> d["coder-debug: show it, narrow it down,<br/>prove the cause on a copy"]
    d -- "not shown or not proven" --> p2(["Parked: what is missing"])
    d -- "proven" --> t["coder-tasks: a task<br/>for each repair"]
    t --> r["coder-run-tasks:<br/>one commit each"]
    r --> n{"Did anything<br/>change?"}
    n -- "no" --> p3(["Parked: the same code<br/>would fail again"])
    n -- "yes" --> q["Quick check,<br/>new review round"]
```

- **"Red without the change too?"** is tried, not guessed: the same command runs in a throwaway worktree of the main branch.
- **A cause counts as proven** when one change on the copy makes the problem go away, and taking it back brings the problem back.
- **Each repair costs a review round.** So a failure at the end uses the same five rounds as a finding at the start.

## 4. Prove it: verify and full checks

Tests say that the parts do what their authors thought. `coder-verify` runs the whole as a user would.

```mermaid
flowchart TD
    s["Bring the branch onto<br/>the current main branch"] --> e["Write down input and<br/>expected result"]
    e --> b["Build and start"]
    b --> x["Use it, and try<br/>to break it"]
    x --> c["Compare"]
    c --> z["Stop what<br/>was started"]
    z --> v{"As<br/>expected?"}
    v -- "yes" --> full["Full checks, once"]
    v -- "no" --> why["Find the cause"]
```

The expectation is written down **before** the product runs, so that the output can't colour it.

If there is nothing to run, as for a change to documents, or if it can't be started here, the result is `VERIFY SKIPPED` with the reason. That doesn't stop the unit, but it stands in the pull request.

## 5. The main branch moves

While a unit is being worked on, others merge. Before each push and each merge, the branch is brought up to date:

```mermaid
flowchart TD
    a{"Does the branch have<br/>the newest base?"} -- "yes" --> go(["Push or merge"])
    a -- "no" --> n{"Three rebases<br/>used?"}
    n -- "yes" --> park(["Parked: the base<br/>keeps moving"])
    n -- "no" --> r["Rebase"]
    r -- "no conflict" --> c{"Full checks<br/>green?"}
    c -- "yes" --> go
    c -- "no" --> why["Find the cause,<br/>repair, review"]
    r -- "conflict" --> k["Resolve it so that<br/>both sides survive"]
    k --> q["Quick check"] --> cr["One extra review round"] --> v["Verify and<br/>full checks again"] --> a
```

- **A conflict costs none of the five rounds.** The review after it is an extra one: a unit isn't to be parked because a colleague was faster.
- **"Take ours" or "take theirs"** for a whole file is not a resolution. If both sides can't be kept, the unit is parked.
- **If the project's rules for agents have changed** on the main branch, even a clean rebase goes through the quick check and that extra round, because the code may now break a rule.
- **If a merge by somebody else canceled the checks,** that is counted separately, up to five times. Nothing is wrong with the unit then.

## 6. CI and the merge

```mermaid
flowchart TD
    p["Pushed, as a draft"] --> w["Look every<br/>two minutes"]
    w --> r{"Red?"}
    r -- "yes" --> n{"The first<br/>red?"}
    n -- "yes" --> why["Find the cause,<br/>repair, review, push"] --> w
    n -- "no" --> pk(["Parked"])
    r -- "no" --> k{"In conflict,<br/>or canceled<br/>by a merge?"}
    k -- "yes" --> rb["Rebase and push"] --> w
    k -- "no, green" --> l{"May it<br/>merge?"}
    l -- "no" --> sh(["SHIPPED"])
    l -- "yes" --> dr{"Still a<br/>draft?"}
    dr -- "yes" --> rd["Mark it ready"] --> w
    dr -- "no" --> b{"Newest<br/>base?"}
    b -- "no" --> rb
    b -- "yes" --> m(["Merge exactly<br/>this commit"])
```

- **No result after two hours:** the loop waits once more for as long, then parks the unit.
- **Two greens before a merge.** Marking a pull request as ready can start further checks. So only a green that was read *after* that counts.
- **Exactly this commit.** The merge names the commit that was tested. If somebody pushes in between, GitHub refuses it.
- **Checks that fail by chance:** by default every red is real. A profile can name known ones; they are run once more without counting.
- **A repository without CI** counts as green. The report says `no CI ran`.
- **A stacked unit** is never merged by the loop. You do that, from the bottom up.

## 7. A question, or a stop

```mermaid
flowchart TD
    q["The worker needs a decision"] --> a{"Covered by<br/>your approval?"}
    a -- "yes" --> go["Go on, and<br/>write it down"]
    a -- "no" --> h{"A hard stop?"}
    h -- "no, and<br/>recommendations is on" --> rec["Take the recommended answer,<br/>write it down with the others"] --> go
    h -- "no, and<br/>recommendations is off" --> p["PARKED,<br/>with question and options"]
    h -- "yes" --> p
    p --> y["You are asked,<br/>or you use answer"]
    y --> f["A fresh worker<br/>applies your answer"] --> go
```

There are three kinds of stop:

| Kind | Example | How it goes on |
|---|---|---|
| Question | "Should an empty list be an error?" | you choose an option, or use your own words |
| Hard stop | a command that isn't on the launch sheet; deleting data | the same, and `recommendations` never answers it |
| Report | five rounds used; a check that is red on the main branch too | repair the cause, then `retry=<unit>` |

With `retry`, the unit goes on where it stopped, and what it has used up stays used up. If it stopped at a limit, say what you allow in addition:

```text
/sergios-tech:coder-loop resume <run folder> retry=B one more rebase
```

The other units don't wait for your answer, only those that build on this one. An answer counts only if it comes from you. A message from another session is none, and neither is silence.

## 8. A worker fails

A tool crashes, or a worker ends without a usable result. This cycle belongs to the conductor:

```mermaid
flowchart LR
    e["Failure, or evidence<br/>that doesn't fit"] --> n{"The first<br/>for this unit?"}
    n -- "yes" --> w["A fresh worker goes on<br/>from the files"]
    n -- "no" --> x(["ERROR,<br/>in the report"])
```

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
