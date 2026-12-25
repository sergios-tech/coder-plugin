# sergios-tech

Skills that review, simplify and verify a code change in any language, turn what is left to do into a task list, and work through that list. They need only `git` and the session's own tools: no other plugin and no second AI tool.

| Skill | What it does | Last line of its report |
|---|---|---|
| `/sergios-tech:coder-review` | Searches the change for bugs from several viewpoints and has each finding checked independently. `--fix` repairs the proven ones. | `REVIEW PASS`, `FINDINGS`, `INCOMPLETE` or `SKIPPED` |
| `/sergios-tech:coder-simplify` | Makes changed code easier to maintain without changing its behaviour. Undoes any edit that breaks a check. `--report` only proposes. | `SIMPLIFY DONE`, `CLEAN`, `PROPOSED` or `SKIPPED` |
| `/sergios-tech:coder-verify` | Runs the product as its user would and reports what happened. `--fix` repairs failures. | `VERIFY PASS`, `FAIL` or `SKIPPED` |
| `/sergios-tech:coder-ship-check` | Simplifies the change, then verifies it with repairs, and gives one summary before you commit. `--report` changes nothing. | the last line of `coder-verify` |
| `/sergios-tech:coder-tasks` | Turns findings, plan steps or a specification into a `TASKS.md` in which each task stands alone and names its proof. A table shows which task covers each acceptance criterion. | `TASKS WRITTEN` or `NONE` |
| `/sergios-tech:coder-run-tasks` | Works through a task list: a fresh agent for each task, a check of its proof, and one commit. Goes on where it stopped after a cleared or closed session. | `TASKS DONE`, `STOPPED` or `NONE` |

By default the first three take the branch's commits since the default branch plus uncommitted and untracked files. `--base <ref>` compares with another ref, and `--dir <path>` works on another checkout. None of the skills pushes or posts anything, and only `coder-run-tasks` commits.

`coder-ship-check` takes the uncommitted work if there is any, because that is what you are about to commit, and otherwise the branch.

`coder-tasks` writes its list to `~/.local/state/sergios-tech/tasks/`, or to the folder given with `--dir`. It never overwrites a list, and it marks each step that needs your approval, such as deleting data.

`coder-run-tasks` asks its questions before the first task, so you can leave it alone afterwards. It commits only the files of the task at hand, never a file that you had changed before the run. A task that fails twice is taken out of the working tree and kept as a patch beside the list. Its progress is in `.tasks-state.md`, next to the list or, for a list inside a repository, in `~/.local/state/sergios-tech/tasks/`.

The agent `sergios-tech:task-executor` does one task from a list in a context of its own, proves it with a check, and returns a short summary. It never commits, and it leaves out a destructive step that the user has not approved.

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
- `coder-simplify` may edit files and run the usual test, type check and lint commands. Those include `node`, `python3` and `npx`, so it runs the project's code too.
- `coder-verify` may build and start the project.
- `coder-tasks` may read the project and write only to its own folder in `~/.local/state/`. With `--dir`, the session itself must allow the write.
- `coder-run-tasks` is pre-approved to keep its records and to commit through `scripts/task-run.sh`. The session must allow its agents to edit files and run the project's checks.

Use `coder-simplify`, `coder-verify` and `coder-ship-check`, which runs both, only on code you would run yourself.

In a headless run, reviewers still working ten minutes after the session's last turn are stopped, and the session's error output names the setting that lifts this limit. Lift it for large changes.

## Scripts

- `scripts/freeze-change.sh` captures the change for the first three skills without touching the checkout or the index.
- `scripts/git-read.sh` is git for reading only.
- `scripts/find-skill.sh` finds a skill by name, so that a recipe or a task can refer to one.
- `scripts/task-folder.sh` makes the folder for a new task list, and `scripts/check-tasks.sh` checks a list for missing proofs, wrong dependencies and gaps in its coverage table.
- `scripts/task-run.sh` keeps the records of a run: what is done, what can run next, and one commit per task.

They need bash 3.2 or newer and git, and work without the GNU tools that macOS lacks.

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
