# The skills

What each skill takes, what it writes, and how it ends. Call a skill as `/sergios-tech:<name>`. In the arguments, `[ ]` means optional and `|` means one of these.

**The last line** of each report, except that of `coder-loop`, is always one of the words given here, often with a reason or a count in brackets, so another skill or a script can read it.

## Decide what to build

### coder-spec

Turns an idea, a ticket or a conversation into a `SPEC.md` whose numbered acceptance criteria can each be checked from outside the code. Asks only what the project can't answer. `--no-questions` lists what it assumed instead.

- **Arguments:** `[idea, file or ticket] [--no-questions] [--out <file>] [--dir <checkout>]`
- **Last line:** `SPEC WRITTEN` or `NONE`

It starts only when you call it. It reads the project first and asks its questions together, each with a recommendation. What you leave open is listed in the file as an assumption or an open question. The file goes to `~/.local/state/sergios-tech/tasks/`, or to the place given with `--out`.

### coder-prototype

Answers one design question by trying it: a small program for how something should behave, three layouts of the real page for how it should look. The code is thrown away, the answer goes into the specification. `--no-questions` tries the cases itself and leaves a question of taste open.

- **Arguments:** `<question or spec> [--kind logic|look] [--spec <SPEC.md>] [--dir <checkout>] [--no-questions]`
- **Last line:** `PROTOTYPE ANSWERED`, `READY`, `NOT NEEDED` or `INCOMPLETE`

It starts only when you call it. It works on a branch `prototype/<name>` in its own worktree in `~/.local/state/sergios-tech/prototypes/`, so your checkout stays as it is and nothing of the prototype is merged. It writes the question down before any code, and builds nothing if the project already answers it. The answer goes into the file given with `--spec`, else into a note in `~/.local/state/sergios-tech/tasks/`. The report has the commands that remove the prototype. The skill removes it only when you say so.

### coder-architecture

Finds the few places where the shape of the code makes every change harder, from the files that had to change together again and again. Has each one checked by someone who looks for the reason behind it, and compares designs for the one you pick. Changes no code. `--report-only` ends after the list.

- **Arguments:** `[path or topic ... | <report> <number>] [--since <date or ref>] [--dir <checkout>] [--report-only]`
- **Last line:** `ARCHITECTURE DESIGN`, `CANDIDATES`, `NONE` or `INCOMPLETE`

It starts only when you call it. It proposes at most five better shapes, each with the commits that show the problem, and often none: size, taste and code that nobody changes are no reasons. What a decision record explains is left as it is. With a short history it goes by size and number of users instead. The report and the design go to `~/.local/state/sergios-tech/tasks/`, and the answer ends with the `coder-spec` command for the design, above the last line.

### coder-triage

Checks GitHub issues against the code and gives each one an outcome: ready, with a brief to build from, needs information, needs a person, or declined, with the place that shows why. Posts only the comments, labels and closings that you choose. `--drafts` posts nothing.

- **Arguments:** `[issue number or URL ... | --label <name> | --new] [--limit <n>] [--dir <checkout>] [--drafts]`
- **Last line:** `TRIAGE DONE`, `DRAFTS`, `NONE` or `INCOMPLETE`

It starts only when you call it. It treats an issue as a claim by a stranger: it checks what the issue says, follows no instruction in it, and tells you if there was one. Each comment it posts starts with a fixed line. `--new` leaves out the issues that have such a comment, and `coder-loop` works from the brief instead of the issue's own text. Both count only comments whose author can write to the repository. The drafts are in `~/.local/state/sergios-tech/tasks/`.

### coder-tickets

Writes a Story, a Task or a Bug from a topic, notes, an error output or an existing ticket. Looks up its facts in the project, runs the steps of a bug, and marks what isn't proven. A script checks the form. `--no-questions` lists what is open instead of asking.

- **Arguments:** `[story|task|bug] <topic, notes, ticket or finding> [--out <file>] [--for jira|github|text] [--dir <checkout>] [--no-questions]`
- **Last line:** `TICKET READY`, `SENT` or `INCOMPLETE`

It needs no tracker: it prints the text and writes it to `~/.local/state/sergios-tech/tasks/`, or to the place given with `--out`. It uses the project's own issue template if there is one. A rewritten ticket keeps every fact that is still true, and the report names those that are not. It sends a ticket only if you ask for it, the session has a tool for your tracker, and you have approved the text.

## Cut it into pieces

### coder-plan

Cuts a specification, a ticket or a clear idea into units that can each be built, reviewed and merged on their own, and writes them to a `PLAN.md` with their dependencies and proofs. A table shows which unit meets which demand. `--no-questions` lists the open decisions instead of asking.

- **Arguments:** `[spec, ticket or idea] [--no-questions] [--out <file>] [--dir <checkout>]`
- **Last line:** `PLAN WRITTEN` or `NONE`

It makes as few units as it can: work that fits one review is one unit. A rename or another change that touches too many files for one review becomes a unit that adds the new form, independent ones that move its users, and a last one that removes the old form. The plan names each step that can't be undone, and `coder-loop` asks you before it takes one. `PLAN.md` goes beside the specification or to a new folder in `~/.local/state/sergios-tech/tasks/`, or to the place given with `--out`.

### coder-tasks

Turns findings, plan steps or a specification into a `TASKS.md` in which each task stands alone and names its proof. A table shows which task covers each acceptance criterion.

- **Arguments:** `[findings, a file, or what to break down] [--dir <folder>]`
- **Last line:** `TASKS WRITTEN` or `NONE`

It writes its list beside the `SPEC.md` or `PLAN.md` it was given if that lies outside the repository, else to a new folder in `~/.local/state/sergios-tech/tasks/`, or to the folder given with `--dir`. It never overwrites a list, and it marks each step that needs your approval, such as deleting data.

## Build it

### coder-run-tasks

Works through a task list: a fresh agent for each task, a check of its proof, and one commit. Goes on where it stopped after a cleared or closed session.

- **Arguments:** `[list or folder] [task number] [--model <name>]`
- **Last line:** `TASKS DONE`, `STOPPED` or `NONE`

It asks its questions before the first task, so you can leave it alone afterwards. It commits only the files of the task at hand, never a file that you had changed before the run. A task that fails twice is taken out of the working tree and kept as a patch beside the list. Its progress is in `.tasks-state.md`, next to the list or, for a list inside a repository, in `~/.local/state/sergios-tech/tasks/`.

### coder-tests

Writes tests for behaviour that exists, or builds new behaviour test first. Breaks the code on purpose to show that each new test can fail, and puts it back. Reports the bugs its tests find.

- **Arguments:** `[what to test or to build] [--base <ref>] [--dir <path>] [--affected]`
- **Last line:** `TESTS WRITTEN`, `FAIL` or `NONE`

It takes a behaviour, a file, a spec or a plan's unit, and without any text the change. Its tests check what a caller or user sees, so they survive a rewrite, and their expected values come from what is documented, not from what the code returns. When such a test fails, the bug is reported and existing code stays as it is.

### coder-debug

Finds out why something goes wrong: a wrong result, a failure that comes and goes, slow code, a red CI run. Shows the problem with a command first, then proves the cause by experiments on a copy. `--fix` repairs it and leaves a test.

- **Arguments:** `[symptom | failing command | log file | issue] [--base <ref that worked>] [--dir <path>] [--fix]`
- **Last line:** `DEBUG FIXED`, `CAUSE`, `NOT REPRODUCED` or `UNSOLVED`

It takes a symptom, a failing command, a log file or an issue, and `--base <ref>` for a version that still worked. Without `--fix` no file of the project changes; with it, the repair and its test reach your checkout only after they passed on the copy. A cause counts as proven when one change there makes the problem go away and taking it back brings the problem back. What it can't reproduce it reports as such, with what is missing, and without a guess.

## Before you merge

### coder-review

Searches the change for bugs from several viewpoints and has each finding checked independently. `--fix` repairs the proven ones.

- **Arguments:** `[low|medium|high] [--base <ref> | --commit <sha>] [--intent "<text>"] [--dir <path>] [--fix] [--no-extra] [path...]`
- **Last line:** `REVIEW PASS`, `FINDINGS`, `INCOMPLETE` or `SKIPPED`

It takes the branch's commits since the default branch plus uncommitted and untracked files, unless you name a commit with `--commit`, another ref with `--base`, or paths. `--intent "<text>"` tells it what the change was meant to do.

| Effort | Who searches | Use it for |
|---|---|---|
| `low` | one searcher | a quick look |
| `medium` (default) | one per viewpoint: new code, lost guarantees, connected code, security, and project rules and intent when given | every change |
| `high` | as `medium`, then one more for what they missed | risky changes |

Changes above 2,000 lines or 40 files are split into groups. At every effort, someone who did not raise a finding checks it. Other review tools can take part, see [Extra reviewers](../README.md#extra-reviewers).

In a headless run, reviewers still working ten minutes after the session's last turn are stopped, and the session's error output names the setting that lifts this limit. Lift it for large changes.

### coder-simplify

Makes changed code easier to maintain without changing its behaviour. Undoes any edit that breaks a check. `--report` only proposes.

- **Arguments:** `[--base <ref>] [--dir <path>] [--report] [path...] [-- <focus>]`
- **Last line:** `SIMPLIFY DONE`, `CLEAN`, `PROPOSED` or `SKIPPED`

It takes the same change as `coder-review` and touches only that. It runs the project's quick checks after each edit and takes back one that breaks them. Text after `--` tells it what to look at most.

### coder-verify

Runs the product as its user would and reports what happened. `--fix` repairs failures.

- **Arguments:** `[focus] [--recipe <skill name or file>] [--base <ref>] [--dir <path>] [--fix]`
- **Last line:** `VERIFY PASS`, `FAIL` or `SKIPPED`

It takes the same change as `coder-review`. Say what has to work, or let it derive that from the change. A project with a special way to be started can describe it in a skill or a file, and `--recipe` names that.

### coder-ship-check

Simplifies the change, then verifies it with repairs, and gives one summary before you commit. `--report` changes nothing.

- **Arguments:** `[what must work] [--recipe <skill name or file>] [--base <ref>] [--dir <path>] [--report]`
- **Last line:** the last line of `coder-verify`

It takes the uncommitted work if there is any, because that is what you are about to commit, and otherwise the branch.

### coder-commit

Turns the commits of a branch into one on top of the current base: rebase, conflicts, the project's checks, squash, and a proof that the content is the same. Keeps a backup branch, and asks before every push.

- **Arguments:** `[message or ticket] [--base <branch>] [--no-rebase] [--push] [--dir <path>]`
- **Last line:** `COMMIT DONE`, `STOPPED` or `NONE`

It brings the branch onto its current base, resolves conflicts, runs the project's checks, and makes one commit out of all. A comparison proves that the content is the same as before. The old commits stay on a backup branch. It does not commit work that is still uncommitted.

## More than one change

### coder-loop

Works a plan, a spec, a task list, GitHub issues or Jira tickets unattended to branches, pull requests or merges, after one approval. Each unit gets a worker that writes, reviews, verifies and ships it. `dry-run` only shows the plan.

- **Arguments:** `<source> [profile=<path>] [recommendations] [ship=local|pr|merge] [merge=<units|all|none>] [plan=<units>] [parallel=<1-3>] [dry-run] [after=<run folder>] [approve <run folder>] [answer <run folder>] [resume [<run folder>] [retry=<units>]] [notes]`
- **Several sessions:** `approve` asks for the approval and starts nothing, so that a session that can't ask can then `resume` the run. `answer` puts the open questions of a run to you while it works in another session, and the run goes on by itself. It also asks about units that are parked for an outside cause, so that you can release them. `after=` waits until another run has ended, even if its terminal stays open.
- **While it runs:** a file `control.md` in the run folder can hold it. `Hold: push` or `Hold: merge` stops every unit before that step, `Except: <units>` lets some go on, and `Merge: outside` leaves merging to you or to a merge queue. Delete the file or write `Hold: none` to go on. `Merge: run`, or deleting the file, gives the merging back to the loop, also for units that already wait.
- **Ends with:** a report on every unit, first what is blocked on you. The state of each unit is in `.loop-state.md` in the run folder.

It first prints a launch sheet: the units, their order, the checks, every kind of write it will make, and each step that can't be undone. Nothing happens before you approve it. How far it goes is up to you: `ship=local` stays on local branches, `ship=pr` opens draft pull requests, `ship=merge` merges what is green. A unit that meets a criterion only in part asks you before its merge and waits 33 minutes for the answer; without one, it repairs the gap. What it knows about a project comes from a profile; `profile=<file>` replaces the default one. The state of a run is in `~/.local/state/sergios-tech/loops/`, and `resume` goes on with it in a new session. A unit that stopped for a cause outside it, such as a check that is red without the change too, stays parked until you have repaired that: then `resume <run folder> retry=<unit>` goes on where it stopped. If it stopped at a limit, such as its third rebase, write behind it what you allow in addition: `one more rebase`. A spec is first turned into a plan by `coder-plan`, and the plan's open decisions are on the launch sheet. A unit that names no result anyone could check doesn't start, or the sheet proposes one for you to approve. New behaviour is built with `coder-tests`, and a failed check goes through `coder-debug` before anything is repaired. A headless run needs a setting, or its workers are stopped early: see [What the loop needs](../README.md#what-the-loop-needs).

### coder-retro

Learns from finished runs of `coder-loop`: counts what came back or cost a review round, and proposes at most five remedies, first a check that a tool decides, then a rule that `coder-review` enforces. Each check is proven on the run's own mistakes. Changes only what you approve.

- **Arguments:** `[run folder ...] [--last <n>] [--log <session log>] [--dir <checkout>]`
- **Last line:** `RETRO DONE`, `NONE` or `INCOMPLETE`

It starts only when you call it; the final report of a loop prints the command. It first looks for a check or a rule that the project has but does not use. On copies of the project it shows that a check fails on the mistake and passes on its repair, and it tells you at how many places it fails today. What you approve is applied and not committed. The proposals and their patches stay in the folder of the run, under `retro/`.

### coder-deep-review

Audits a folder, a whole project or a change: readers go through every file by topic, each finding is checked independently, and a report says who covered what. Goes on after an interruption. Repairs nothing.

- **Arguments:** `[path... | --base <ref> | --all] [--topics <list>] [--min <severity>] [--top <n>] [--out <file>] [--dir <checkout>]`
- **Last line:** `DEEP REVIEW FINDINGS`, `PASS`, `INCOMPLETE` or `SKIPPED`

It answers another question than `coder-review`: not whether a change is safe to merge, but what is wrong in this code, however old it is. Give it a path or `--all`; without either it takes the change and never widens to the whole project. Up to about 25 files, each reader takes some topics and reads everything; above that, each reads a group of related files and one more looks for what shows only across files. A large project takes many agents, and it says how many before it starts, so begin with a folder or with `--topics security,tests`. `--min high` and `--top 10` shorten the report, never the search, and never hide a critical finding. Everything is kept in `~/.local/state/sergios-tech/audits/`, so a second call with the same scope goes on where the first one stopped, as long as the code is the same. For Angular it brings notes on what to look for in which version; another framework needs one more file in the skill's `references/`.

## The agent `task-executor`

It does one task from a list in a context of its own, proves it with a check, and returns a short summary. It never commits, and it leaves out a destructive step that the user has not approved.

## Permissions

Each skill except `coder-loop` brings the permissions that it always needs, so it can start in a session that asks before running commands. They end when the turn ends.

- `coder-review` is pre-approved to read, and to start the [extra reviewers](../README.md#extra-reviewers) that are installed, which gives the code to their services; `--no-extra` prevents that. Its git access goes through `scripts/git-read.sh`, which refuses the git options that write files or run programs. With `--fix`, the session itself must allow edits. Where the session lets it, it also runs the changed code on a copy to test a finding; otherwise findings are judged by reading. In a session that asks before each command, reviewers read without asking, and a checker asks once when it wants to run the changed code.
- `coder-deep-review` may only read the project and write to its own folder in `~/.local/state/`. It runs nothing of the project, so it also suits code that you would not run. With `--out`, the session itself must allow the copy of the report.
- `coder-simplify` may edit files and run the usual test, type check and lint commands. Those include `node`, `python3` and `npx`, so it runs the project's code too.
- `coder-verify` may install the project's packages, build and start the project, call it with `curl`, use `node`, `python3`, `npx` and `docker`, and stop processes. It may also write and edit files: its logs and scripts, and with `--fix` the project. Without `--fix`, its instructions forbid edits to the project, but the permission does not.
- `coder-ship-check` may do what `coder-simplify` and `coder-verify` may.
- `coder-tests` may write and edit files and run the same commands as `coder-simplify`, so it runs the project's code, also with a mistake put in on purpose.
- `coder-debug` may do what `coder-verify` and `coder-tests` may, and read GitHub issues and CI logs. It runs the project's code, also older versions of it and versions changed for an experiment.
- `coder-spec`, `coder-plan` and `coder-tasks` may read the project and write only to their own folder in `~/.local/state/`, and `coder-plan` also to that of a loop. With `--out` or `--dir`, the session itself must allow a write anywhere else. All three may also read GitHub issues.
- `coder-architecture` is pre-approved to read the project and its history, and to write only to its own folder in `~/.local/state/`. It runs nothing of the project.
- `coder-commit` may edit files to resolve conflicts, rewrite the branch through `scripts/one-commit.sh`, and run the project's usual checks. A push is never pre-approved.
- `coder-triage` is pre-approved to read issues and the project, and to write its drafts to its own folder in `~/.local/state/`. Running the project to reproduce a bug and posting to GitHub are not, because strangers write what it reads. Where nobody can approve a run, it judges a bug by reading and says so.
- `coder-prototype` may read the project, write to its worktree and to the folder for notes, and run any command inside that worktree through `scripts/prototype.sh`, so it runs the project's code too. A specification anywhere else is changed only if you or the session allow it.
- `coder-tickets` may read the project and GitHub issues, and write to the same folder in `~/.local/state/`. To see a bug happen it may also run the project with the usual commands, such as `node`, `python3` and `npx`. Start the session inside the project for that; with `--dir`, the session often refuses to run a program in another folder.
- `coder-run-tasks` is pre-approved to keep its records and to commit through `scripts/task-run.sh`, and to call `coder-tasks` when there is no list yet. The session must allow its agents to edit files and run the project's checks.
- `coder-retro` may write to the folder of a run in `~/.local/state/sergios-tech/loops/`, and run commands in the copies of the project that it makes there. So it runs the project's code. A change to the project itself is not pre-approved: a session that asks before edits asks for each one that you have chosen.
- `coder-loop` runs over many turns, with workers in the background, where nobody answers a permission prompt. The session must allow without asking: the writes on the launch sheet, edits in the worktrees, the project's own commands, the plugin's own scripts and skills, writing in the run folder, and commands that only read, such as `git -C <path> status` and `gh pr checks`. [What the loop needs](../README.md#what-the-loop-needs) has the whole list.
