# sergios-tech

Skills that review, simplify and verify a code change in any language, turn what is left to do into a task list, work through that list, and run whole batches of work unattended. They need only `git` and the session's own tools: no other plugin and no second AI tool.

| Skill | What it does | Last line of its report |
|---|---|---|
| `/sergios-tech:coder-review` | Searches the change for bugs from several viewpoints and has each finding checked independently. `--fix` repairs the proven ones. | `REVIEW PASS`, `FINDINGS`, `INCOMPLETE` or `SKIPPED` |
| `/sergios-tech:coder-deep-review` | Audits a folder, a whole project or a change: readers go through every file by topic, each finding is checked independently, and a report says who covered what. Goes on after an interruption. Repairs nothing. | `DEEP REVIEW FINDINGS`, `PASS`, `INCOMPLETE` or `SKIPPED` |
| `/sergios-tech:coder-simplify` | Makes changed code easier to maintain without changing its behaviour. Undoes any edit that breaks a check. `--report` only proposes. | `SIMPLIFY DONE`, `CLEAN`, `PROPOSED` or `SKIPPED` |
| `/sergios-tech:coder-verify` | Runs the product as its user would and reports what happened. `--fix` repairs failures. | `VERIFY PASS`, `FAIL` or `SKIPPED` |
| `/sergios-tech:coder-loop` | Works a plan, a spec, a task list, GitHub issues or Jira tickets unattended to branches, pull requests or merges, after one approval. Each unit gets a worker that writes, reviews, verifies and ships it. `dry-run` only shows the plan. | a report on every unit |
| `/sergios-tech:coder-retro` | Learns from finished runs of `coder-loop`: counts what came back or cost a review round, and proposes at most five remedies, first a check that a tool decides, then a rule that `coder-review` enforces. Each check is proven on the run's own mistakes. Changes only what you approve. | `RETRO DONE`, `NONE` or `INCOMPLETE` |
| `/sergios-tech:coder-ship-check` | Simplifies the change, then verifies it with repairs, and gives one summary before you commit. `--report` changes nothing. | the last line of `coder-verify` |
| `/sergios-tech:coder-triage` | Checks GitHub issues against the code and gives each one an outcome: ready, with a brief to build from, needs information, needs a person, or declined, with the place that shows why. Posts only the comments, labels and closings that you choose. `--drafts` posts nothing. | `TRIAGE DONE`, `DRAFTS`, `NONE` or `INCOMPLETE` |
| `/sergios-tech:coder-architecture` | Finds the few places where the shape of the code makes every change harder, from the files that had to change together again and again. Has each one checked by someone who looks for the reason behind it, and compares designs for the one you pick. Changes no code. `--report-only` ends after the list. | `ARCHITECTURE DESIGN`, `CANDIDATES`, `NONE` or `INCOMPLETE` |
| `/sergios-tech:coder-spec` | Turns an idea, a ticket or a conversation into a `SPEC.md` whose numbered acceptance criteria can each be checked from outside the code. Asks only what the project can't answer. `--no-questions` lists what it assumed instead. | `SPEC WRITTEN` or `NONE` |
| `/sergios-tech:coder-prototype` | Answers one design question by trying it: a small program for how something should behave, three layouts of the real page for how it should look. The code is thrown away, the answer goes into the specification. `--no-questions` tries the cases itself and leaves a question of taste open. | `PROTOTYPE ANSWERED`, `READY`, `NOT NEEDED` or `INCOMPLETE` |
| `/sergios-tech:coder-plan` | Cuts a specification, a ticket or a clear idea into units that can each be built, reviewed and merged on their own, and writes them to a `PLAN.md` with their dependencies and proofs. A table shows which unit meets which demand. `--no-questions` lists the open decisions instead of asking. | `PLAN WRITTEN` or `NONE` |
| `/sergios-tech:coder-tasks` | Turns findings, plan steps or a specification into a `TASKS.md` in which each task stands alone and names its proof. A table shows which task covers each acceptance criterion. | `TASKS WRITTEN` or `NONE` |
| `/sergios-tech:coder-run-tasks` | Works through a task list: a fresh agent for each task, a check of its proof, and one commit. Goes on where it stopped after a cleared or closed session. | `TASKS DONE`, `STOPPED` or `NONE` |
| `/sergios-tech:coder-tests` | Writes tests for behaviour that exists, or builds new behaviour test first. Breaks the code on purpose to show that each new test can fail, and puts it back. Reports the bugs its tests find. | `TESTS WRITTEN`, `FAIL` or `NONE` |
| `/sergios-tech:coder-debug` | Finds out why something goes wrong: a wrong result, a failure that comes and goes, slow code, a red CI run. Shows the problem with a command first, then proves the cause by experiments on a copy. `--fix` repairs it and leaves a test. | `DEBUG FIXED`, `CAUSE`, `NOT REPRODUCED` or `UNSOLVED` |
| `/sergios-tech:coder-commit` | Turns the commits of a branch into one on top of the current base: rebase, conflicts, the project's checks, squash, and a proof that the content is the same. Keeps a backup branch, and asks before every push. | `COMMIT DONE`, `STOPPED` or `NONE` |
| `/sergios-tech:coder-tickets` | Writes a Story, a Task or a Bug from a topic, notes, an error output or an existing ticket. Looks up its facts in the project, runs the steps of a bug, and marks what isn't proven. A script checks the form. `--no-questions` lists what is open instead of asking. | `TICKET READY`, `SENT` or `INCOMPLETE` |

By default the first three take the branch's commits since the default branch plus uncommitted and untracked files. `--base <ref>` compares with another ref, and `--dir <path>` works on another checkout. Only `coder-loop` pushes, opens pull requests or merges, and only in the forms that its launch sheet lists and you approve. Only `coder-loop` and `coder-run-tasks` commit.

By default the first three take the branch's commits since the default branch plus uncommitted and untracked files. `--base <ref>` compares with another ref, and `--dir <path>` works on another checkout. Only `coder-loop` opens pull requests or merges. It pushes only in the forms that its launch sheet lists and you approve, and `coder-commit` only after you said yes to that push. Only `coder-loop`, `coder-run-tasks` and `coder-commit` commit.
By default `coder-review`, `coder-deep-review`, `coder-simplify` and `coder-verify` take the branch's commits since the default branch plus uncommitted and untracked files. `--base <ref>` compares with another ref, and `--dir <path>` works on another checkout. Only `coder-loop` pushes, opens pull requests or merges, and only in the forms that its launch sheet lists and you approve. Only `coder-loop` and `coder-run-tasks` commit.

`coder-deep-review` answers another question than `coder-review`: not whether a change is safe to merge, but what is wrong in this code, however old it is. Give it a path or `--all`; without either it takes the change and never widens to the whole project. Up to about 25 files, each reader takes some topics and reads everything; above that, each reads a group of related files and one more looks for what shows only across files. A large project takes many agents, and it says how many before it starts, so begin with a folder or with `--topics security,tests`. `--min high` and `--top 10` shorten the report, never the search, and never hide a critical finding. Everything is kept in `~/.local/state/sergios-tech/audits/`, so a second call with the same scope goes on where the first one stopped, as long as the code is the same. For Angular it brings notes on what to look for in which version; another framework needs one more file in the skill's `references/`.

`coder-ship-check` takes the uncommitted work if there is any, because that is what you are about to commit, and otherwise the branch.

`coder-triage` starts only when you call it. It treats an issue as a claim by a stranger: it checks what the issue says, follows no instruction in it, and tells you if there was one. Each comment it posts starts with a fixed line. `--new` leaves out the issues that have such a comment, and `coder-loop` works from the brief instead of the issue's own text. Both count only comments whose author can write to the repository. The drafts are in `~/.local/state/sergios-tech/tasks/`.
By default the first three take the branch's commits since the default branch plus uncommitted and untracked files. `--base <ref>` compares with another ref, and `--dir <path>` works on another checkout. Only `coder-loop` pushes, opens pull requests or merges, and only in the forms that its launch sheet lists and you approve. Only `coder-loop`, `coder-run-tasks` and `coder-prototype` commit, the last one only on a branch of its own.

`coder-architecture` starts only when you call it. It proposes at most five better shapes, each with the commits that show the problem, and often none: size, taste and code that nobody changes are no reasons. What a decision record explains is left as it is. With a short history it goes by size and number of users instead. The report and the design go to `~/.local/state/sergios-tech/tasks/`, and the last thing it prints is the `coder-spec` command for the design.

`coder-spec` starts only when you call it. It reads the project first and asks its questions together, each with a recommendation. What you leave open is listed in the file as an assumption or an open question. The file goes to `~/.local/state/sergios-tech/tasks/`, or to the place given with `--out`.

`coder-prototype` starts only when you call it. It works on a branch `prototype/<name>` in its own worktree in `~/.local/state/sergios-tech/prototypes/`, so your checkout stays as it is and nothing of the prototype is merged. It writes the question down before any code, and builds nothing if the project already answers it. The answer goes into the file given with `--spec`, else into a note in `~/.local/state/sergios-tech/tasks/`. The report has the commands that remove the prototype. The skill removes it only when you say so.

`coder-plan` makes as few units as it can: work that fits one review is one unit. A rename or another change that touches too many files for one review becomes a unit that adds the new form, independent ones that move its users, and a last one that removes the old form. The plan names each step that can't be undone, and `coder-loop` asks you before it takes one. `PLAN.md` goes beside the specification or to a new folder in `~/.local/state/sergios-tech/tasks/`, or to the place given with `--out`.

`coder-tasks` writes its list beside the `SPEC.md` or `PLAN.md` it was given, else to a new folder in `~/.local/state/sergios-tech/tasks/`, or to the folder given with `--dir`. It never overwrites a list, and it marks each step that needs your approval, such as deleting data.

`coder-run-tasks` asks its questions before the first task, so you can leave it alone afterwards. It commits only the files of the task at hand, never a file that you had changed before the run. A task that fails twice is taken out of the working tree and kept as a patch beside the list. Its progress is in `.tasks-state.md`, next to the list or, for a list inside a repository, in `~/.local/state/sergios-tech/tasks/`.

`coder-loop` first prints a launch sheet: the units, their order, the checks, every kind of write it will make, and each step that can't be undone. Nothing happens before you approve it. How far it goes is up to you: `ship=local` stays on local branches, `ship=pr` opens draft pull requests, `ship=merge` merges what is green. What it knows about a project comes from a profile; `profile=<file>` replaces the default one. The state of a run is in `~/.local/state/sergios-tech/loops/`, and `resume` goes on with it in a new session. A spec is first turned into a plan by `coder-plan`, and the plan's open decisions are on the launch sheet. A unit that names no result anyone could check doesn't start, or the sheet proposes one for you to approve. New behaviour is built with `coder-tests`, and a failed check goes through `coder-debug` before anything is repaired.

`coder-retro` starts only when you call it; the final report of a loop prints the command. It first looks for a check or a rule that the project has but does not use. On copies of the project it shows that a check fails on the mistake and passes on its repair, and it tells you at how many places it fails today. What you approve is applied and not committed. The proposals and their patches stay in the folder of the run, under `retro/`.

`coder-tests` takes a behaviour, a file, a spec or a plan's unit, and without any text the change. Its tests check what a caller or user sees, so they survive a rewrite, and their expected values come from what is documented, not from what the code returns. When such a test fails, the bug is reported and existing code stays as it is.

`coder-debug` takes a symptom, a failing command, a log file or an issue, and `--base <ref>` for a version that still worked. Without `--fix` no file of the project changes; with it, the repair and its test reach your checkout only after they passed on the copy. A cause counts as proven when one change there makes the problem go away and taking it back brings the problem back. What it can't reproduce it reports as such, with what is missing, and without a guess.

`coder-tickets` needs no tracker: it prints the text and writes it to `~/.local/state/sergios-tech/tasks/`, or to the place given with `--out`. It uses the project's own issue template if there is one. A rewritten ticket keeps every fact that is still true, and the report names those that are not. It sends a ticket only if you ask for it, the session has a tool for your tracker, and you have approved the text.

The agent `sergios-tech:task-executor` does one task from a list in a context of its own, proves it with a check, and returns a short summary. It never commits, and it leaves out a destructive step that the user has not approved.

## Extra reviewers

When Antigravity (`agy`) or Codex is installed and signed in, `coder-review` lets it search the change too. Its findings are checked like all others, and the report says who took part. None is needed, and one that is missing, fails or takes longer than nine minutes never holds up a review.

**The change, and the code around it, then goes to the service of that tool.** To prevent this:

- for one review: `--no-extra`;
- for good: set the variable `CODER_REVIEW_EXTRA` to `off`, in your shell or in the `env` part of your settings or a project's settings. `CODER_REVIEW_EXTRA=codex` or `agy` allows only that one.

Each tool gets a copy of the code in a temporary folder, may only read, and does not see the other variables of your session.

## Review effort

| Effort | Who searches | Use it for |
|---|---|---|
| `low` | one searcher | a quick look |
| `medium` (default) | one per viewpoint: new code, lost guarantees, connected code, security, and project rules and intent when given | every change |
| `high` | as `medium`, then one more for what they missed | risky changes |

Changes above 2,000 lines or 40 files are split into groups. At every effort, someone who did not raise a finding checks it.

## Permissions

Each skill pre-approves what it always needs, so it can start in a session that asks before running commands.

- `coder-review` is pre-approved only to read. Its git access goes through `scripts/git-read.sh`, which refuses the git options that write files or run programs. With `--fix`, the session itself must allow edits. Where the session lets it, it also runs the changed code on a copy to test a finding; otherwise findings are judged by reading.
- `coder-deep-review` may only read the project and write to its own folder in `~/.local/state/`. It runs nothing of the project, so it also suits code that you would not run. With `--out`, the session itself must allow the copy of the report.
- `coder-simplify` may edit files and run the usual test, type check and lint commands. Those include `node`, `python3` and `npx`, so it runs the project's code too.
- `coder-verify` may build and start the project.
- `coder-tests` may write and edit files and run the same commands as `coder-simplify`, so it runs the project's code, also with a mistake put in on purpose.
- `coder-debug` may do what `coder-verify` and `coder-tests` may, and read GitHub issues and CI logs. It runs the project's code, also older versions of it and versions changed for an experiment.
- `coder-spec`, `coder-plan` and `coder-tasks` may read the project and write only to their own folder in `~/.local/state/`, and `coder-plan` also to that of a loop. With `--out` or `--dir`, the session itself must allow a write anywhere else. `coder-spec` and `coder-plan` may also read GitHub issues.
- `coder-architecture` is pre-approved to read the project and its history, and to write only to its own folder in `~/.local/state/`. It runs nothing of the project. Where the session runs subagents in the background, it asks you before it writes the report, because the approval ends with the turn.
- `coder-commit` may edit files to resolve conflicts, rewrite the branch through `scripts/one-commit.sh`, and run the project's usual checks. A push is never pre-approved.
- `coder-triage` is pre-approved to read issues and the project, and to write its drafts to its own folder in `~/.local/state/`. Running the project to reproduce a bug and posting to GitHub are not, because strangers write what it reads. Where nobody can approve a run, it judges a bug by reading and says so.
- `coder-prototype` may read the project, write to its worktree and to the folder for notes, and run any command inside that worktree through `scripts/prototype.sh`, so it runs the project's code too. A specification anywhere else is changed only if you or the session allow it.
- `coder-tickets` may read the project and GitHub issues, and write to the same folder in `~/.local/state/`. To see a bug happen it may also run the project with the usual commands, such as `node`, `python3` and `npx`. Start the session inside the project for that; with `--dir`, the session often refuses to run a program in another folder.
- `coder-run-tasks` is pre-approved to keep its records and to commit through `scripts/task-run.sh`. The session must allow its agents to edit files and run the project's checks.
- In a session that asks before each command, the reviewers of `coder-review` read without asking. A checker asks once when it wants to run the changed code; if you decline, it judges by reading.
- `coder-retro` may write to the folder of a run in `~/.local/state/sergios-tech/loops/`, and run commands in the copies of the project that it makes there. So it runs the project's code. A change to the project itself is not pre-approved: a session that asks before edits asks for each one that you have chosen.
- `coder-loop` runs over many turns, with workers in the background, where nobody answers a permission prompt. The session must allow the writes on the launch sheet and the project's own commands without asking.

Use `coder-simplify`, `coder-verify`, `coder-ship-check`, which runs both, `coder-tests`, `coder-debug`, `coder-retro`, `coder-prototype` and, for a bug, `coder-tickets` only on code you would run yourself.

In a headless run, reviewers still working ten minutes after the session's last turn are stopped, and the session's error output names the setting that lifts this limit. Lift it for large changes.

## Scripts

- `scripts/freeze-change.sh` captures the change for the skills that judge or test one, without touching the checkout or the index.
- `scripts/git-read.sh` is git for reading only.
- `scripts/audit-run.sh` keeps the books of an audit: the files in scope, divided among the readers, whether each answer is complete and quotes code that is really there, what is still to do, and the report.
- `scripts/task-folder.sh` makes the folder for a new spec, plan or task list. `scripts/check-tasks.sh` checks a list for missing proofs, wrong dependencies and gaps in its coverage table, and `scripts/check-plan.sh` does the same for a plan and its open decisions.
- `scripts/task-folder.sh` makes the folder for a new spec, plan, task list or ticket. `scripts/check-tasks.sh` checks a list for missing proofs, wrong dependencies and gaps in its coverage table, and `scripts/check-plan.sh` does the same for a plan and its open decisions. `scripts/check-ticket.sh` checks a ticket for its title, its blocks, vague criteria and leftovers of the template.
- `scripts/issue-read.sh` reads GitHub issues through `gh`: which are new, and the newest brief by someone with write access.
- `scripts/change-history.sh` reads the history and prints the files that change most, those repaired most often, and the pairs that change together in different folders.
- `scripts/find-skill.sh` finds a skill by name, so that a recipe or a task can refer to one.
- `scripts/task-folder.sh` makes the folder for a new spec, plan, task list or report. `scripts/check-tasks.sh` checks a list for missing proofs, wrong dependencies and gaps in its coverage table, and `scripts/check-plan.sh` does the same for a plan and its open decisions.
- `scripts/loop-wait.sh` holds the waits and locks of a loop: a pull request's checks, a worker, a long job.
- `scripts/retro.sh` prints the facts of a finished loop run, and makes copies of the project to prove a remedy on.
- `scripts/task-run.sh` keeps the records of a run: what is done, what can run next, and one commit per task.
- `scripts/extra-review.sh` runs the extra reviewers of `coder-review` in the background, through `scripts/agy-review.sh` and `scripts/codex-review.sh`.
- `scripts/hold-turn.sh` keeps a turn open for a moment while subagents work in the background, because a skill's permissions end with the turn.
- `scripts/one-commit.sh` does the git work of `coder-commit`, one checked step at a time, and never pushes.
- `scripts/break-check.sh` breaks the code for one test run, to see whether the tests notice, and puts it back byte for byte, also after an interrupt or a hang.
- `scripts/repeat-run.sh` runs a command many times, side by side if wanted, and counts how often it fails and how long it takes.
- `scripts/prototype.sh` makes the branch and worktree of a prototype, runs its commands and commits there and nowhere else, without the project's git hooks, and removes both again.

They need bash 3.2 or newer and git, and work without the GNU tools that macOS lacks. `issue-read.sh` and `loop-wait.sh` also need `gh` for GitHub.

## Checks

`tests/all.sh` runs all of these. They also need Python 3.9 or newer.

| Check | Fails when |
|---|---|
| `tests/check.sh` | a skill or agent has the wrong form, or names a file or skill that does not exist |
| `tests/leak-scan.py --commits` | a file or commit holds a private name, address, id or credential |
| `tests/originality-check.py` | a file shares 12 or more words in a row with text by someone else |
| `tests/scripts.sh` | one of the two scripts above misbehaves |
| `tests/checks.sh` | one of the first three checks misses a planted example |

The leak scan and the originality check each read a list from `~/.config/sergios-tech-plugin/`: `private-words.txt` and `third-party.txt`. The lists are not published. Without them, these two checks report that they were not complete.

## License

[MIT](LICENSE)
