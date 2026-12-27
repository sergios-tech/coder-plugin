# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.4.0] - 2026-12-27

### Added

- **`coder-loop`**: `answer <run folder>` also asks about units that are parked for an outside cause. Once you say that it
  is repaired, the working run goes on with them.

## [0.3.0] - 2026-12-27

### Added

- **`coder-loop`**: `answer <run folder>` puts the open questions of a run to you while it works in another session. The
  run then goes on by itself.

## [0.2.1] - 2026-12-27

### Fixed

- **`coder-loop`**: checks that were canceled because somebody merged no longer count as a failure. The unit moves onto
  the new base and its checks start again.

## [0.2.0] - 2026-12-27

### Added

- **`coder-loop`**: a run can be held before it pushes or merges, for single units or all, with a `control.md` in its
  folder. It can also leave merging to somebody else or to the forge's merge queue, and goes on once the pull request
  is merged.
- **`coder-loop`**: `after=<run folder>` starts a run once another one has ended.
- **`coder-loop`**: `approve <run folder>` records the launch approval without starting the run, so that a session
  which can't ask can start it. An answer recorded in another form is named.
- **`coder-loop`**: the launch sheet lists units and open pull requests that change the same files.
- **`coder-tests`**: `--affected` runs only the affected tests, for a caller that runs the whole suite later.

### Changed

- **`coder-loop`**: a worker no longer runs the whole test suite while it builds a unit. The full checks do that once.
- **`coder-review`**: a finding that needs an input which nobody can plausibly supply is at most low. It is still
  reported, but no longer keeps a loop repairing.

## [0.1.0] - 2026-12-26

The first release: 18 skills, one agent, and the scripts and checks behind them.

### Added

- **`coder-review`**: searches a change for bugs from several viewpoints, then has each finding
  checked by someone who did not raise it. `--fix` repairs the proven ones. A new test that can't fail is a
  finding too.
- **`coder-deep-review`**: audits a folder, a whole project or a change by topic, has each finding checked by
  someone who did not raise it, and writes a report that says who covered what. It goes on after an interruption and
  repairs nothing. Notes for Angular say what to look for in which version.
- **`coder-simplify`**: makes changed code easier to maintain without changing its behaviour, and
  undoes any edit that breaks a check.
- **`coder-verify`**: runs the product as its user would and reports what happened. `--fix` repairs
  failures.
- **`coder-loop`**: works a batch of units unattended to branches, pull requests or merges after one
  approval, with a worker for each unit, and resumes in a new session.
  A unit without a checkable result doesn't start. A failure is explained by `coder-debug` before it is repaired,
  and a pull request says what was observed, how to undo the change and what it could break. At `ship=local`, a unit
  that needs several others starts from a merge of their branches.
  A unit that stopped for a cause outside it goes on with `resume <run folder> retry=<unit>` once that is repaired.
- **`coder-retro`**: learns from finished runs of `coder-loop`. It counts what came back or cost a review round and
  proposes a check, a rule or another remedy for it, each with the exact edit. A check is first shown to fail on the
  mistake and to pass on its repair. The final report of `coder-loop` prints the command that starts it.
- **`coder-ship-check`**: simplifies a change, verifies it and gives one summary before a commit.
- **`coder-triage`**: checks GitHub issues against the code, gives each one an outcome and drafts the comment. It
  posts only what you choose, and `coder-loop` works from the brief that it writes for a ready issue.
- **`coder-architecture`**: finds the few places where the shape of the code makes every change harder, has each
  checked by someone who looks for the reason behind it, and compares designs for the one you pick. It changes
  no code.
- **`coder-spec`**: turns an idea, a ticket or a conversation into a specification with numbered acceptance
  criteria. It asks only what the project can't answer, and with `--no-questions` it lists what it assumed.
- **`coder-prototype`**: answers one design question by trying it, with a small program or three layouts of a page,
  on a throwaway branch in its own worktree, and writes the answer into the specification.
- **`coder-plan`**: cuts a specification, a ticket or a clear idea into units that can each be built, reviewed
  and merged on their own, with their dependencies, proofs and open decisions, in a file that `coder-loop` reads.
- **`coder-tasks`**: turns findings, plan steps or a specification into a task list in which each task
  stands alone, names its proof, and shows which acceptance criterion it covers.
- **`coder-run-tasks`**: works through a task list with a fresh agent and one commit per task, and goes on
  where it stopped after a cleared or closed session.
- **`coder-tests`**: writes tests for behaviour that exists, or builds new behaviour test first. It breaks the
  code on purpose to show that each new test can fail, and reports the bugs its tests find.
- **`coder-debug`**: finds out why something goes wrong, from a symptom, a failing command, a log or an issue. It
  shows the problem first and proves the cause by experiments on a copy. `--fix` repairs it and leaves a test.
- **`coder-commit`**: turns a branch into one commit on its current base and proves that the content is the same.
  It keeps a backup branch and asks before every push. **`scripts/one-commit.sh`** does the git work.
- **`coder-tickets`**: writes a Story, a Task or a Bug for any tracker, with facts from the project, steps that
  were run and criteria that a test can prove wrong. An existing ticket keeps what is still true.
- **`task-executor`**: an agent that does one task from a list in a context of its own, proves it with
  a check, and returns a short summary.
- **`scripts/freeze-change.sh`** captures the change for the skills that judge one, and
  **`scripts/git-read.sh`** gives them git for reading only.
- **`scripts/issue-read.sh`** reads GitHub issues and counts a brief only if its author has write access.
- **`scripts/change-history.sh`** prints the files that change most, those repaired most often, and the pairs that
  change together in different folders. It leaves out generated files and what only moves or formats code.
- **`scripts/audit-run.sh`** keeps the books of an audit: its files, readers, findings, checks and report.
- **`scripts/find-skill.sh`** finds a skill by name in the project, among the user's skills or in a plugin.
- **`scripts/task-folder.sh`** makes the folder for a spec, a plan, a task list, a report or a ticket and never reuses one
  that is in use. **`scripts/check-tasks.sh`** checks a list, **`scripts/check-plan.sh`** a plan and
  **`scripts/check-ticket.sh`** a ticket before it is handed over.
- **`scripts/loop-wait.sh`** holds the waits and locks of a loop.
- **`scripts/retro.sh`** prints the facts of a loop run and tries remedies on copies of the project.
- **`scripts/task-run.sh`** keeps the records of a run and makes its commits.
- **Extra reviewers** for `coder-review`: Antigravity and Codex search the change too when they are installed.
  `--no-extra` or `CODER_REVIEW_EXTRA=off` prevents it. **`scripts/extra-review.sh`** runs them.
- **`scripts/hold-turn.sh`** keeps a turn open while subagents work in the background.
- **`scripts/break-check.sh`** breaks the code for one test run and puts it back byte for byte, also after an
  interrupt, a hang or a hard kill.
- **`scripts/repeat-run.sh`** runs a command many times and counts how often it fails and how long it takes.
- **`scripts/prototype.sh`** makes, runs, commits and removes a prototype in its own worktree, and works nowhere else.
- **Checks** in `tests/`, all run by `tests/all.sh`: the form of skills and agents, private details in files
  and commits, wording shared with other authors, and tests for the scripts and for the checks.

[Unreleased]: https://github.com/sergios-tech/sergios-tech-plugin/compare/v0.4.0...HEAD
[0.4.0]: https://github.com/sergios-tech/sergios-tech-plugin/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/sergios-tech/sergios-tech-plugin/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/sergios-tech/sergios-tech-plugin/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/sergios-tech/sergios-tech-plugin/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/sergios-tech/sergios-tech-plugin/releases/tag/v0.1.0
