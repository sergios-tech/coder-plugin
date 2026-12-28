# How the loop works

`coder-loop` takes a batch of work and brings each piece to a branch, a pull request or a merge. You approve once. This page goes from the whole picture down to the single file. The repeated work inside one unit, such as reviewing and repairing, has its own page: [the cycles](cycles.md).

**In short**
- [The idea](#the-idea)
- [Who does what](#who-does-what)

**In detail**
- [From the source to your approval](#from-the-source-to-your-approval)
- [Which unit goes when](#which-unit-goes-when)
- [The states of a unit](#the-states-of-a-unit)
- [How a result is believed](#how-a-result-is-believed)
- [What is on disk](#what-is-on-disk)
- [Going on after an interruption](#going-on-after-an-interruption)
- [Holding a run](#holding-a-run)
- [What it never does](#what-it-never-does)

## The idea

```mermaid
flowchart TD
    src["Your work<br/>plan, spec, task list,<br/>issues or tickets"] --> cut["Units<br/>each can be<br/>merged alone"]
    cut --> sheet["Launch sheet<br/>what, in which order,<br/>with which commands"]
    sheet --> ok{"You<br/>approve?"}
    ok -- "revise" --> cut
    ok -- "yes" --> w["Workers<br/>one for each unit,<br/>up to 3 at a time"]
    w --> out["Branches,<br/>pull requests<br/>or merges"]
    out --> rep["Report<br/>first what is<br/>blocked on you"]
```

Four thoughts are behind it:

1. **One approval, and it is exact.** The launch sheet lists each kind of command that changes something. What isn't on it doesn't happen.
2. **Nobody judges their own work.** Whoever finds a bug doesn't decide whether it is one, and the loop checks a worker's evidence before it believes that a unit is done.
3. **Everything is in files.** A crash, a cleared context or a new session costs at most the stage that was running.
4. **Better to stop than to guess.** Every cycle has a limit. A unit that reaches one is parked with its reason, and the others go on.

## Who does what

| | Does | Never |
|---|---|---|
| **You** | write the requirement, approve the launch, answer what only you can decide | |
| **The conductor**, your session | makes the units, asks you, sends out workers, watches pipelines, checks evidence, writes the report | reads or edits code |
| **A worker**, one for each unit | writes, tests, has it reviewed, runs it, ships it | asks you directly, or touches another unit's files |
| **Helpers** of a worker | do one task, search for bugs, or check one finding | see what the others think |

One unit from start to finish, when nothing goes wrong and you chose `ship=merge`:

```mermaid
sequenceDiagram
    actor You
    participant C as Conductor
    participant W as Worker
    participant H as Helpers
    participant G as GitHub
    You->>C: PLAN.md ship=merge
    C->>You: launch sheet
    You->>C: Approve
    C->>W: unit A
    W->>W: code, tests,<br/>quick check
    W->>H: find the bugs
    H-->>W: checked findings
    W->>W: repair, review again,<br/>run it, full checks
    W->>G: push, draft pull request
    W-->>C: CI-PENDING
    C->>C: compare the<br/>evidence with git
    loop every two minutes
        C->>G: finished?
    end
    G-->>C: green
    C->>W: a fresh worker
    W->>G: mark it ready
    W-->>C: CI-PENDING
    G-->>C: green again
    C->>W: a fresh worker
    W->>G: merge exactly this commit
    W-->>C: MERGED
    C->>You: report
```

A worker doesn't sit and wait for CI. It ends, and a new one takes over from the files when there is a result. That keeps the place free for another unit.

## From the source to your approval

```mermaid
flowchart TD
    a["Read the profile<br/>and find the run folder"] --> b["Read the source"]
    b --> c{"A specification?"}
    c -- "yes" --> d["coder-plan writes the plan"] --> e
    c -- "no" --> e["One unit for each piece<br/>and for each repository"]
    e --> f["For each unit: base branch, blockers,<br/>existing work, something to check?"]
    f --> g["Find the project's checks<br/>and overlapping files"]
    g --> h["Launch sheet"]
    h --> i{"dry-run?"}
    i -- "yes" --> j(["Stop. Nothing written<br/>outside the run folder"])
    i -- "no" --> k{"Your answer"}
    k -- "Revise" --> f
    k -- "Cancel" --> l(["Stop"])
    k -- "Approve" --> m["Copy the approved commands<br/>into the run's state"]
    m --> n(["Start"])
```

Until you approve, it only reads. Not even a `git fetch` happens, because that already writes into your repository.

**What makes a unit "not ready".** It stays on the sheet with its reason, and the rest runs:

| Reason | Meaning |
|---|---|
| `no checkable requirement` | nothing in its text could be checked afterwards |
| `cycle A, B` | the units wait for each other |
| `ext:12 not done` | it waits for something outside this run |
| `lane ... has no local clone` | its repository isn't on this computer |
| `blockers ... run side by side` | it needs two unfinished units at once, which one pull request can't show cleanly |

**Existing work.** If a branch or pull request for a unit is there already, the loop looks at its author. Your own is continued, somebody else's is left alone.

## Which unit goes when

A unit can start when everything it waits for is done. An example with four units:

```mermaid
flowchart LR
    A["A: add the column"] --> B["B: fill it on import"]
    A --> C["C: show it in the list"]
    D["D: correct a typo"]
```

- A and D start at once.
- With `ship=merge`, B and C wait until A is **merged**. Then they start from the new main branch, side by side.
- With `ship=pr`, nothing gets merged during the run. So B and C are **stacked**: each starts from A's branch, and its pull request shows only its own part. You merge from the bottom up: A first. The report gives the order.
- With `ship=local`, it is the same with local branches.

**Side by side, but not everywhere.** Up to three units run at once, each in its own worktree. Some steps would disturb each other, for example because both start a server on port 3000. They take a *lock*, so one waits for the other:

| Lock | Held during | Waits at most |
|---|---|---|
| `verify` | quick check, running the product, full checks | 120 minutes |
| `merge-<repository>-<branch>` | the merge | 60 minutes |

These are the locks of the default profile; [your own profile](setup.md#5-write-a-profile-if-you-need-one) can define others.

**A unit that waits for a parked one** is not given up at once. Only when nothing can bring the other one back in this run does it become `SKIPPED`, with that reason.

## The states of a unit

```mermaid
flowchart TD
    PEN["PENDING"] -- "blockers done" --> REA["READY"]
    PEN -- "blockers can't<br/>be done" --> SKI(["SKIPPED"])
    REA -- "worker starts" --> RUN["RUNNING"]
    RUN -- "failed twice" --> ERR(["ERROR"])
    RUN <-- "stops with a question,<br/>goes on with your answer" --> PAR(["PARKED"])
    RUN -- "ship=local" --> SHI(["SHIPPED"])
    RUN <-- "pushed, and back when<br/>there is something to do" --> CIP["CI-PENDING"]
    CIP -- "green" --> SHI
    RUN -- "merged" --> MER(["MERGED"])
```

"Something to do" means: merge it, repair what is red, or resolve a conflict.

| State | Meaning |
|---|---|
| `PENDING` | waits for another unit |
| `READY` | could start, waits for a free worker |
| `RUNNING` | a worker has it |
| `CI-PENDING` | pushed; the loop watches its checks |
| `SHIPPED` | done, as far as you allowed: a local branch, or a green draft pull request |
| `MERGED` | merged, and the ticket or issue is settled if the profile says so |
| `PARKED` | stopped, with a question for you or a reason |
| `ERROR` | failed twice for technical reasons; after the first time, a fresh worker tried again |
| `SKIPPED` | done elsewhere, somebody else's, or no longer possible |

The run ends when each unit is in one of the last five states and no question is waiting for its answer.

## How a result is believed

A worker that says "done" isn't believed for that. Each stage leaves one line in the unit's `STATE.md`: what ran, how it ended, for **which commit**, and when. Shortened:

```text
- 2 Gates       | PASS | lint 0 errors; 41 tests passed                        | Head 3f9c2ab | ...
- 3 Review      | PASS | round 2: REVIEW PASS                                  | Head 3f9c2ab | ...
- 4 Verify      | PASS | VERIFY PASS                                           | Head 3f9c2ab | ...
- 5 Full checks | PASS | npm run test exit 0, 812 passed; npm run build exit 0 | Head 3f9c2ab | ...
- 6 Ship        | PASS | pushed https://github.com/acme/shop/pull/31           | Head 3f9c2ab | ...
```

```mermaid
flowchart TD
    r["Worker reports a result"] --> a{"Does its file say<br/>the same?"}
    a -- "no" --> e["Counts as a failure"]
    a -- "yes" --> b{"Is the branch at<br/>exactly this commit?"}
    b -- "no" --> e
    b -- "yes" --> c{"Has each stage passed<br/>for this commit?"}
    c -- "no" --> e
    c -- "yes" --> d{"Does the pull request<br/>show it too?"}
    d -- "no" --> e
    d -- "yes" --> f["Accepted"]
```

**New code makes old evidence worthless.** From the quick check on, a line counts only for the commit it names. Whoever changes one more character after the review goes back to the quick check and through the review again. There is one exception: when only the history changes, as in a rebase without conflicts, the results are carried over once a check on the new commit is green. The line says so.

## What is on disk

Each run has one folder, by default `~/.local/state/sergios-tech/loops/<project>-<source>/`:

```text
.loop-state.md        one row for each unit, your answers, the approved commands
UNITS.md              the units with their requirements
launch-sheet.md       what you approved
revisions.md          your changes to the sheet, if any
control.md            yours: holds the run
A/                    everything about unit A
  STATE.md            stage, commit, evidence, decisions, open question
  review-1.md ...     the report of each review round
  debug-1.md ...      why something failed
  fix-1/TASKS.md ...  what was repaired, task by task
  pr-body.md          the text of the pull request
wt/A-shop/            the worktree of unit A
locks/                who holds which lock
```

Each file has exactly one writer. The conductor writes the table, a worker writes its unit's folder. You can read everything at any time, without disturbing the run.

## Going on after an interruption

`/sergios-tech:coder-loop resume` finds the run and looks at each unit:

```mermaid
flowchart TD
    s["resume"] --> l{"Is another session<br/>driving this run?"}
    l -- "yes" --> x(["Stop, change nothing"])
    l -- "no" --> u["For each unit"]
    u --> a{"What does<br/>its file say?"}
    a -- "finished, but nobody<br/>heard about it" --> b["Accept the result"]
    a -- "in the middle<br/>of something" --> c["A fresh worker starts at the first<br/>stage without valid evidence"]
    a -- "waits for CI" --> d["Watch the checks again"]
    a -- "has a question" --> e["Ask you, or use<br/>the answer that is there"]
```

A fresh worker first tidies up: it takes back a half-finished rebase and looks at each change that wasn't committed. What belongs to the unit is committed and reviewed like all other code, the rest is removed. In the worktrees of the default profile, that can never be work of yours.

A worker counts as dead only after an hour without a sign. Whoever waits for a lock or a long build gives a sign regularly.

## Holding a run

Write a file `control.md` into the run folder. Each line is optional:

```text
Hold: push
Except: A, D
Merge: outside
```

| Line | Effect |
|---|---|
| `Hold: push` | no unit pushes or merges, but everything before that goes on |
| `Hold: merge` | pull requests are opened, none is merged |
| `Except: A, D` | these may go on all the same |
| `Merge: outside` | you or a merge queue do the merging; the loop waits and then finishes the unit |

To go on, write `Hold: none` or delete the file. The file can only slow the run down: nothing in it approves a command.

## What it never does

- Run a command that changes something outside its folders and isn't on the approved launch sheet.
- Force a push onto a branch that it neither made nor took over at the launch, or overwrite commits that somebody else pushed.
- Change a database schema, delete data or remove features, unless the launch sheet names that step for that unit.
- Start a deployment or a release by hand. What your pipeline does by itself after a merge still happens.
- Rewrite your acceptance criteria, or leave out that one wasn't met.
- Take your silence for a yes.

Next: [the cycles inside a unit](cycles.md).
