# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.8.9] - 2026-12-31

### Changed

- In native Windows, such as PowerShell, every skill now stops with a message that says what it needs: bash, on Linux,
  macOS or WSL. Before, the scripts failed there with errors that didn't name the cause. The README and the setup page
  say so too.

## [0.8.8] - 2026-12-29

### Changed

- `coder-loop`: a unit that meets an acceptance criterion only in part now waits 33 minutes for your answer before the
  worker repairs the gap. It used to wait 90. The launch sheet names the time. What happens afterwards is the same.
- `coder-loop`: the skill sets this time in a single place, and a test compares the documentation with it.

The versions 0.8.5 to 0.8.7 were not published.

## [0.8.4] - 2026-12-29

### Changed

- The repository is now called `coder-plugin`. The plugin is still `sergios-tech`, so its commands and the way to install
  it stay the same. Links and git addresses with the earlier names are redirected.
- The README and the setup page explain the error `Cannot add marketplace "sergios-tech"`, which appears when the
  marketplace was added from its older address, and what to do about it.

## [0.8.3] - 2026-12-29

### Changed

- `coder-loop`: a unit that meets an acceptance criterion only in part is no longer merged as it is when nobody answers
  within 90 minutes. The worker repairs the gap, once, and the unit goes through review, verification and all checks
  again. Only what is still not met then, or can't be repaired, is merged with the remark `Not met`, and the final
  report says what was tried. The launch sheet announces the rule.
- `coder-loop`: the final report ends with a section of its own that shows the `coder-retro` command for the run, ready
  to copy. It used to be a single line below the clean-up commands.

## [0.8.2] - 2026-12-29

### Changed

- The marketplace has a repository of its own: `sergios-tech/plugins`. The documentation installs from there. The list
  in `sergios-tech/code-display` stays, so nothing changes for those who added it.

## [0.8.1] - 2026-12-29

### Changed

- The repository is now called `sergios-tech-coder-plugin`. The plugin is still `sergios-tech`, so its commands and the
  way to install it stay the same. GitHub redirects links to the old name.

## [0.8.0] - 2026-12-28

### Changed

- The documentation describes what 0.6.0 and 0.7.0 changed: how open findings are compared with the acceptance
  criteria, and that `coder-loop` asks before it merges a unit that meets one only in part. It names the limit of 90
  minutes wherever it says who answers questions, and how to rule out such a merge: `ship=pr`.
- The picture "A question, or a stop" shows this question.

### Fixed

- "What it never does" said that the loop never takes silence for a yes. Since 0.7.0 there is this one exception.

## [0.7.0] - 2026-12-28

### Added

- `coder-loop` asks before it merges a unit that meets an acceptance criterion only in part, also with
  `recommendations`. Without an answer after 90 minutes the unit is merged with the remark `Not met`, and the final
  report says that nobody answered. Other units don't wait, and neither does a unit that the run does not merge. The
  launch sheet announces the rule.

## [0.6.0] - 2026-12-28

### Changed

- `coder-loop`: before a push, a worker compares everything it leaves open with the acceptance criteria. That now
  includes follow-ups, problems that are older than the change, and its own deliberate choices, not only minor
  findings. The pull request names each criterion that is not met in full and never describes it as met. A server or
  network that does not answer counts only when a criterion speaks of it.

## [0.5.6] - 2026-12-28

### Fixed

- `coder-loop`: a worker compares each minor finding that stays open with the acceptance criteria. If one shows that a
  criterion is not met in full, the pull request says so before the merge, and not only the ticket afterwards.

## [0.5.5] - 2026-12-28

### Added

- README: an example of the whole way from one prompt to finished pull requests, with all 18 skills in one picture, a
  description of each step, and the same picture as text.

### Fixed

- The picture "The way from idea to merge" shows the paragraphs of the loop apart again.

## [0.5.4] - 2026-12-28

### Changed

- All diagrams of the documentation are drawn by hand now, in one style, with a text description for screen readers.
  They are in `docs/diagrams/`.

## [0.5.3] - 2026-12-28

### Added

- Documentation, linked from the README:
  - [Setup](docs/setup.md): installing, preparing a project, permissions, profiles, a first run, runs without a screen,
    and what to do when something doesn't work.
  - [How to use it](docs/usage.md): which skill for what, and handing over a batch step by step.
  - [How the loop works](docs/how-the-loop-works.md): from the whole picture to the single file, with diagrams.
  - [The cycles](docs/cycles.md): how building, reviewing, repairing, CI and merging repeat, and every limit.

## [0.5.2] - 2026-12-28

### Fixed

- **`coder-loop`**: a run no longer takes it as a reason that the user was told something and did not object. In a
  session without anybody at the screen, nobody had read it.
- **`coder-loop`**: a worker no longer starts its tests while another unit still holds the lock for them. The answer
  "waiting" now says so, and the instructions name the ways to call it that are safe.

## [0.5.1] - 2026-12-28

### Fixed

- **`coder-loop`**: a worker no longer rewords an acceptance criterion so that it fits what was built. A criterion that
  is met only in part stays as written, is marked `Not met`, and the final report shows it first.
- **`coder-loop`**: a worker no longer holds its push back until somebody else's change has merged. That blocked the
  repository for the units behind it.
- **`coder-tests`**, `scripts/break-check.sh`: two checks that started in one checkout at the same moment could get in
  each other's way. One gave up, or, rarely, the broken line stayed in the file. They now always run one after another.

## [0.5.0] - 2026-12-27

A review of the whole plugin. Its findings were checked by somebody else before they were repaired.

### Security

- **`coder-review`**: text of a ticket that is passed on as the intent can no longer run as a shell command.
- `scripts/git-read.sh` no longer reads files outside the repository.

### Changed

- **`coder-loop`**: a review finding that was there before the change is reported and no longer repaired, unless the
  requirement fails without it. A finding that comes from an earlier repair makes the worker look at that repair as a
  whole instead of patching it again.
- **`coder-loop`**: the launch sheet names the extra reviewers that get the code, and all permissions a run needs.
- The documents say more exactly what each skill may do without asking, and what an extra reviewer can read.

### Fixed

- **`coder-loop`**
  - A finished run lets go even if its terminal stays open. A run with `after=` used to wait for ever, and nobody else
    could resume it.
  - A draft whose merge is left to others is marked ready, instead of a new worker being started again and again.
  - A run notices every answer given with `answer`, also after a resume and just before it finishes.
  - Waiting for somebody else's merge also ends on a conflict, or when `control.md` changes. A hold is read again
    directly before each push and merge.
  - A pull request that somebody merges or closes while its checks run is noticed at once.
  - Locks: a branch name with a slash works, a wait starts from zero after an interruption, a half-made lock is removed,
    and two sessions can't take over the same run at the same moment.
  - A unit that was parked because the forge didn't answer can go on with `retry=`.
  - A recommendation is no longer recorded as your answer.
- **`coder-deep-review`**
  - An audit in which nobody said what they read, or whose findings nobody checked, no longer ends with `PASS`.
  - Projects with a space in their path can be audited.
- **`coder-commit`**
  - After a conflict, changes made in a merge inside the branch can no longer be lost without a word.
  - A branch with one commit and a merge of its base is squashed instead of refused.
  - The printed commands work in a folder with a space in its name.
- **`coder-run-tasks`** and **`coder-tasks`**: a task that is proven by a look is accepted, a file that you commit
  during a break can be used, lists with Windows line ends work, and a list in which everything waits for you is valid.
- **`coder-tests`**: `--affected` keeps every step from running the whole suite, also for the tasks of a plan.
- **`coder-spec`**, **`coder-plan`** and **`coder-tickets`**: with `--dir`, an issue number is looked up in that project.
- **`coder-prototype`** works only in folders that it made, also before the first one exists.
- **`coder-ship-check`** works in a repository without a commit.
- An edit made in the same second as the last commit is no longer missing from the change under review.
- An extra reviewer that fails without a message is reported as failed.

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

[Unreleased]: https://github.com/sergios-tech/coder-plugin/compare/v0.8.8...HEAD
[0.8.8]: https://github.com/sergios-tech/coder-plugin/compare/v0.8.4...v0.8.8
[0.8.4]: https://github.com/sergios-tech/coder-plugin/compare/v0.8.3...v0.8.4
[0.8.3]: https://github.com/sergios-tech/coder-plugin/compare/v0.8.2...v0.8.3
[0.8.2]: https://github.com/sergios-tech/coder-plugin/compare/v0.8.1...v0.8.2
[0.8.1]: https://github.com/sergios-tech/coder-plugin/compare/v0.8.0...v0.8.1
[0.8.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.6...v0.6.0
[0.5.6]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.5...v0.5.6
[0.5.5]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.4...v0.5.5
[0.5.4]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.3...v0.5.4
[0.5.3]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.2...v0.5.3
[0.5.2]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/sergios-tech/coder-plugin/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/sergios-tech/coder-plugin/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/sergios-tech/coder-plugin/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/sergios-tech/coder-plugin/releases/tag/v0.1.0
