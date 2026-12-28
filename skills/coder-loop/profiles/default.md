# Default profile

Used when `/sergios-tech:coder-loop` gets no `profile=`. Format: `profile-format.md`.

## Lanes

- A lane is the git repository a unit changes; its name is the repository root's directory name.
- Split order: a source item that names several repositories becomes one unit per repository (coder-loop SKILL.md "Split"), in the order the item names them.
- Workspace mode: `worktree`. Each unit gets one worktree, at `<run folder>/wt/<unit>-<repo>/`; the main clone is never touched and needs no clean tree.
- Any units may run together, up to `parallel`, in the same lane or not. Stages 2, 4 and 5 run one unit at a time across the run, under lock `verify`: test runners (a Playwright or Cypress web server) and sergios-tech:coder-verify start servers on the project's ports, where one unit's server would answer another unit's checks. Merges are serialized per target branch: hold lock `merge-<repo>-<target branch>` for the merge step.
- Repositories that are never lanes: none.

## Bases

- Base branch = the repository's default branch, as `origin/<branch>`: `git -C <repo dir> symbolic-ref --short refs/remotes/origin/HEAD`, else `gh repo view --json defaultBranchRef -q .defaultBranchRef.name`. A lane with no `origin` remote uses the local branch checked out in its main clone at launch.
- Branch name: `<source id>-<slug>`, the unit's source id (state-format.md `Split:`) and a kebab-case slug of the title.
- Stacking, same lane only: a unit whose unmerged blocker is `SHIPPED` (a local branch or a Draft PR) or `CI-PENDING` branches from the blocker's pushed branch, `origin/<blocker branch>` (at level `local`, its local branch; coder-loop worker-brief "Stages", 0 Prepare). At level `pr` its Draft PR targets that branch. A stacked unit ships at most at `pr` and never merges by itself; the user lands the stack bottom-first, and the final report lists it in that order.
- Several unmerged blockers in one lane whose branches do not form a line (coder-loop SKILL.md "Schedule", Side-by-side blockers): at level `local` the unit starts from a merge of their local branches once each is `SHIPPED` (worker-brief "Stages", 0 Prepare, Merged start). At level `merge`, blockers in the merge set are awaited until `MERGED`, and the unit starts from the base branch. In every other case it cannot start, because its PR would show the other units' changes too: not ready, `blockers <ids> run side by side: needs ship=local or ship=merge`.
- A blocker in another lane gives no stack. The unit starts only when that blocker is `MERGED` or externally done, branches from its own base, and names the blocker in its description.
- Split parts (UNITS.md `Split:`): a later part may start once the part before it is `SHIPPED` or `CI-PENDING` (a local branch or a Draft PR) outside the merge set. It branches from its own base, names that part (with its PR, once it has one) in its description, and stays Draft, outside the merge set (Ship `pr (Draft forced: <unit id> not merged)`), so it never merges before that part has merged. A part before it inside the merge set is awaited until `MERGED`.

## Run folder

`~/.local/state/sergios-tech/loops/<repo>-<slug>/`

- `<repo>`: the starting repository's root directory name (coder-loop SKILL.md launch step 1.2), or `no-repo` for a run started outside every git repository, whatever lanes the units name. The resume glob uses the same name, so launch step 1.3's same-source scan and `resume` find every run started there.
- `<slug>`: kebab-case of the source (file name without extension; `gh-<owner>-<repo>-<selector>`; `jira-<scope>`). An existing folder of another run gets `-2`, `-3`.
- The folder lies outside every git repository and outside the session scratchpad, which a reboot clears.
- Resume glob: `~/.local/state/sergios-tech/loops/<repo>-*/`, `<repo>` as above: the folders `/sergios-tech:coder-loop resume` lists as candidates.

## Stages

| Stage | What runs | Pass condition | Locks |
|---|---|---|---|
| 0 Prepare | In the unit's lane: `git -C <repo dir> fetch origin <base branch>` (a lane with an `origin`; a stacked unit fetches its parent's branch). An adopted unit also fetches its branch (`git -C <repo dir> fetch origin <branch>`, which sets the force-with-lease expected value). Then the worktree. A new branch: `git -C <repo dir> worktree add --no-track -b <branch> <run folder>/wt/<unit>-<repo> <base ref>` (a stacked unit: `origin/<parent branch>`, at level `local` the parent's local branch; an adopted branch: `origin/<branch>`). A branch that already exists locally: `git -C <repo dir> worktree add <run folder>/wt/<unit>-<repo> <branch>`, then `git -C <run folder>/wt/<unit>-<repo> merge --ff-only <start ref>`, `<start ref>` being the ref the new-branch form would use (coder-loop worker-brief "Stages", 0 Prepare, says when). Install the declared dependencies in the worktree with the lockfile's package manager when it has none. | Branch at the start ref or at the adopted head; worktree clean. | none |
| 1 Implement | A unit that reports a bug: worker-brief "Cause first". Route `inline`: new behaviour with `sergios-tech:coder-tests "<behaviour>" --dir <run folder>/wt/<unit>-<repo> --affected`; typecheck and the unit's own test files often; commits on the branch. Route `plan`: `sergios-tech:coder-tasks --dir <run folder>/<unit>/plan` writes the plan, with the commit line of `## Review` and worker-brief's line on `--affected` in its header, then `sergios-tech:coder-run-tasks <run folder>/<unit>/plan`. | The unit's own tests green, or none possible as logged; work committed. The full suite runs at stage 5. | none |
| 2 Gates | The quick check, in the unit's worktree: the detected `typecheck`, `lint` and `build` commands, then the test files the branch touches or affects, run through the test runner's own file or name filter (a runner with no filter: the full test command). | Every command exits 0. | verify |
| 3 Review | `sergios-tech:coder-review medium --fix --base <base ref, or the Base: sha for a stacked unit> --dir <run folder>/wt/<unit>-<repo> --intent "<unit summary>"` in round 1, the same without `--fix` in rounds 2 to 5 (`## Review`). | The review bar. | none |
| 4 Verify | At levels `pr` and `merge`, worker-brief's "Pre-verify sync" with the fetch and rebase forms of `## Ship and merge`. Then `sergios-tech:coder-verify "<unit requirement>" --base <base ref, or the Base: sha for a stacked unit> --dir <run folder>/wt/<unit>-<repo>`, without `--fix`. Add `--recipe <name or file>` when the profile or the project names one: a model-invocable verify skill or a recipe file in the project's instructions. | `VERIFY PASS`, or `VERIFY SKIPPED (<reason>)` noted in STATE.md and the PR description. `VERIFY FAIL (<n> failed)` goes to a fix round (`## Review`). | verify |
| 5 Full checks | The full checks: every gate command detected below, in order, once, on the head the last review round and Verify passed. `SKIPPED` when stage 2 already ran all of them on that head. | Every command exits 0. | verify |
| 6 Ship | Per the ship level in `## Ship and merge`. | Per level. | merge-<repo>-<target branch> (merge step only) |
| 7 Done | `## Done transition`. | Applied, or `None.` | none |

Every stage appends its evidence line before the next stage starts. Any code change after stage 3 returns the unit to stage 2, then a new review round; Verify follows a clean review, and stage 5 runs once, after Verify has passed.

Lock wait limits (coder-loop worker-brief "Locks"): `verify` 120 minutes, since a unit may wait behind other units' gates and verify; `merge-<repo>-<target branch>` the engine's 60.

### Gate commands

Repository-level gates are detected at launch from the base ref (`git -C <repo dir> show <base ref>:<file>`), listed per lane on the launch sheet, and run at stage 5:

- `package.json` scripts named `test`, `lint`, `typecheck`, `build` at the repository root. Package manager from the lockfile (`bun.lock` bun, `yarn.lock` yarn, `pnpm-lock.yaml` pnpm, `package-lock.json` npm); run as `<pm> run <name>`.
- Makefile targets with those four names: `make <target>`.
- Commands that the project's agent instruction files name as checks to run before a commit or PR.
- One command per name: the one an instruction file names wins over a `package.json` script, which wins over a Makefile target.
- Language defaults, only for a lane where the sources above give no test command. Files are read from the base ref's tree (`git -C <repo dir> ls-tree -r --name-only <base ref>`); each match adds its command, and the sheet marks it `(language default)` for the user to correct through `Revise`:
  - Python: `pyproject.toml`, `setup.cfg` or `setup.py` at the root, or any `test_*.py` file → `python3 -m pytest` when `python3 -m pytest --version` exits 0 on this host, else `python3 -m unittest`.
  - .NET: a `*.sln` or `*.csproj` file → `dotnet test`. A build-concurrency hook denial is not a failure: wait for the process it names and retry the same command.
  - Go: `go.mod` → `go test ./...`.
  - Rust: `Cargo.toml` → `cargo test`.
- No command detected in a lane: the launch sheet says so, the stage records `none detected`, and the PR description notes it.
- CI-only steps, listed on the sheet and never run: each `run:` step of the workflows at the base ref (`git -C <repo dir> ls-tree --name-only <base ref> .github/workflows/`, then `git -C <repo dir> show <base ref>:<file>` for each `*.yml` and `*.yaml`) whose command is not one of the lane's gate commands, named `<workflow file> / <job> / <step name, or the first line of run>`, with its command, marked `CI only`. Steps that only set up the job (installing a runtime or packages) are left out. A `gate <lane>: <command>` note makes one a gate.
- Per-file rule, applied by the worker at stage 5 (worker-brief "Stages", 5 Full checks): for each file in `git -C <worktree> diff --name-only <base>...HEAD`, the nearest `package.json` above it and below the root adds its scripts of those four names, run as `cd <package dir> && <pm> run <name>`.

## Review

- Step: `sergios-tech:coder-review medium --fix --base <base ref, or the Base: sha for a stacked unit> --dir <run folder>/wt/<unit>-<repo> --intent "<unit summary>"` in round 1; rounds 2 to 5 run the same command without `--fix`. Each round's report is saved as `<run folder>/<unit>/review-<n>.md`.
- Bar and rounds: worker-brief "Review bar and rounds" as written; this profile does not tighten it. Five rounds at most, and a fix needed once they are used parks the unit; a base-sync conflict resolution gets worker-brief's conflict round outside the five.
- Fix path: `sergios-tech:coder-tasks --dir <run folder>/<unit>/fix-<n>`, then `sergios-tech:coder-run-tasks <run folder>/<unit>/fix-<n>`, for every fix worker-brief "Fix path" names (a review finding, a red full check, a `VERIFY FAIL`, a CI red, a red post-rebase check). Before it, worker-brief "Cause first": `sergios-tech:coder-debug "<failure>" --base <base> --dir <run folder>/wt/<unit>-<repo>`, under lock `verify`, for every failure except a review finding or one that names its own cause. It returns the unit to stage 2, and the next review round counts toward the five. The commit message a fix or plan list's header names (worker-brief "Fix path"): `<source id>: <summary>`.

## Ship and merge

- Ship level: asked at launch (`local`, `pr` or `merge`, with the units that merge). Switches `ship=` and `merge=` answer it. A lane with no `origin`, or an `origin` that is not a GitHub repository, ships at `local`.
- `local`: the branch stays local; end `SHIPPED`; nothing is pushed.
- `pr`: base sync (below), push the branch, open a Draft PR with `gh pr create` or update the open one's description with the `gh api -X PATCH` form (`## Pre-approvable writes`), end `CI-PENDING`. Title `<source id>: <unit title>`. The body holds the requirement or its link, a summary, the parts Observed, Undo and Risk (coder-loop worker-brief "Ship"), the issue line `## Done transition` gives (`Closes #<n>` or `Part of #<n>`), the `## Decisions` table when any, `## Known minor findings`, a `VERIFY SKIPPED` or `none detected` note, and the blocker a stacked unit or a later split part started on (`## Bases`). Names no tooling.
- `merge`: as `pr`, then after a green read the merge step (coder-loop worker-brief "Ship"). A PR still Draft (`gh pr view <n> --repo <owner/repo> --json isDraft -q .isDraft` reads `true`): `gh pr ready <n> --repo <owner/repo>`, end `CI-PENDING`. A ready PR: under lock `merge-<repo>-<target branch>`, fetch the base. Head behind it: release the lock, base sync, push, end `CI-PENDING` again, since the new head needs its own green pipeline. Otherwise `gh pr merge <n> --repo <owner/repo> --<method> --match-head-commit <Head sha>`, then `gh pr view <n> --repo <owner/repo> --json state -q .state`: `MERGED` ends `MERGED`; anything else parks (`Kind: report`, gh's message). A stacked unit never merges by itself.
- Merge queue: none. This profile merges directly. On a base branch that requires a merge queue, `gh pr merge` only queues the PR or turns on auto-merge, so the state read parks every merge: a repository with a merge queue needs a profile of its own.
- Base sync (coder-loop worker-brief "Base sync"): `git -C <repo dir> fetch origin <base branch>`, then `git -C <worktree> rebase origin/<base branch>`; a stacked unit fetches its parent's branch and runs `git -C <worktree> rebase --onto origin/<parent branch> <parent sha in Base:>`. A rebase that changed the lockfile re-runs the stage 0 install command. The post-rebase check is the stage 5 gate commands. Push with the force-with-lease form, or the `--set-upstream` form for a branch never pushed (worker-brief "Ship").
- Merge method: the one method the repository allows (`gh repo view --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed`); when several are allowed, the one its agent instruction files name, else `--squash`. The launch sheet shows it.
- Allowed effects of a merge: whatever the repository's automatic pipeline does. A worker unsure whether the merge starts a deploy or release parks (`Kind: hard-stop`).
- Pipeline status command: `gh pr checks <n> --repo <owner/repo>`, one tab-separated row per check, column 2 holding `pass`, `fail`, `pending`, `skipping` or `cancel`. Terminal when no row says `pending`; red on any `fail` or `cancel`, unless coder-loop's "Canceled by a merge" applies; green when every row is `pass` or `skipping`, and only while `gh pr view <n> --repo <owner/repo> --json mergeable -q .mergeable` reads `MERGEABLE` (`CONFLICTING` is a conflict, so the worker goes through base sync; `UNKNOWN` is read again on the next poll). Every row `skipping`, or `no checks reported` on two reads two minutes apart, means the repository ran no CI on that head: green, noted `no CI ran`. The poll, its two-minute reads and its result lines: coder-loop SKILL.md "CI-PENDING poll".
- Failed-check read: `gh run view <run id> --repo <owner/repo> --log-failed`, `<run id>` from the link in column 4 of the failing row of `gh pr checks`. A check of another service has only its link: read it with `gh api repos/<owner/repo>/commits/<Head sha>/check-runs`.
- Base-changes read (coder-loop SKILL.md "CI-PENDING poll", the instruction check at a green read): `gh api repos/<owner/repo>/compare/<Head sha>...<base branch> -q '.files[] | .filename, (.previous_filename // empty)'`, the files the base changed since the PR's merge base. GitHub lists at most 300 files: a list of 300 counts as incomplete.
- Flaky rule and retry write: none. Every red is real (coder-loop worker-brief's `ci-red` entry).
- Existing work: the lookups of coder-loop sources.md "Existing work" (local branches and the worktrees holding them, remote branches, each remote branch's open PR, and for a GitHub issue unit an open PR whose body names `#<n>`). Own = author equals `gh api user -q .login`: `adopt <branch> <PR>`. Anyone else's: `skip <reason>`, reported.

## Done transition

- GitHub issue unit: `Closes #<n>` in the PR body (`Closes <owner>/<repo>#<n>` across repositories). GitHub applies it when the PR merges into the default branch; the run makes no other issue write.
- An issue split by repository (UNITS.md `Split:`): only the last unit in the split order puts `Closes` in its PR body; the others put `Part of #<n>` (`Part of <owner>/<repo>#<n>` across repositories), so the issue closes when the last part merges.
- Any other source: `None.` The run edits no source file, ticket or checkbox.

## Pre-approvable writes

The launch approval may cover exactly these forms; the launch sheet lists the ones the chosen level needs. Reads (`git ls-remote`, `git branch --list`, `gh pr list`, `gh pr view`, `gh pr checks`, `gh run view`, `gh api repos/<owner/repo>/compare/...` and `.../check-runs`) need no listing.

Every level:

- `git -C <repo dir> fetch origin <base branch>`, and `git -C <repo dir> fetch origin <branch>` for an adopted unit's branch or a stack parent's branch
- `git -C <repo dir> worktree add --no-track -b <branch> <run folder>/wt/<unit>-<repo> <base ref>` (a stacked unit: `origin/<parent branch>`, at level `local` the parent's local branch)
- `git -C <repo dir> worktree add --no-track -b <branch> <run folder>/wt/<unit>-<repo> origin/<branch>` (an adopted branch with no local copy)
- `git -C <repo dir> worktree add <run folder>/wt/<unit>-<repo> <branch>` and `git -C <run folder>/wt/<unit>-<repo> merge --ff-only <start ref>` (a branch that already exists locally; `<start ref>` as stage 0 defines it)
- `git -C <run folder>/wt/<unit>-<repo> merge --no-ff -m "<message>" <parent branch>` and `git -C <run folder>/wt/<unit>-<repo> merge --abort` (level `local`, a unit with several stack parents)
- `git -C <repo dir> worktree add --detach <run folder>/wt/<unit>-base <base ref>` and `git -C <repo dir> worktree remove --force <run folder>/wt/<unit>-base` (a red gate's base check, worker-brief "Base check")
- `<pm install command>` in a worktree (`npm ci`, `pnpm install --frozen-lockfile`, `yarn install --immutable`)
- `git -C <worktree> add [--] <paths>` and `git -C <worktree> commit -m "<message>" [-- <paths>]` on the unit's branch (coder-run-tasks commits this way too)
- `git -C <worktree> restore --staged --worktree -- <paths>` and `git -C <worktree> clean -f -- <paths>` (leftovers in the worktree, worker-brief "Clean tree")
- files under `<run folder>`

Levels `pr` and `merge`:

- `git -C <worktree> push --set-upstream origin <branch>` (a branch never pushed: no `refs/remotes/origin/<branch>`)
- `git -C <worktree> push --force-with-lease=refs/heads/<branch>:<sha> origin <branch>` (a branch the run created or adopted, once pushed; `<sha>` is `git -C <worktree> rev-parse refs/remotes/origin/<branch>`, set by the run's own last push or the adoption fetch, never an `ls-remote` read; worker-brief "Ship")
- `gh pr create --draft --repo <owner/repo> --base <base branch> --head <branch> --title "<title>" --body-file <run folder>/<unit>/pr-body.md`
- `gh api -X PATCH repos/<owner/repo>/pulls/<n> -F body=@<run folder>/<unit>/pr-body.md` (updates the description; `gh pr edit` fails on gh 2.46 with a Projects (classic) GraphQL error)
- `git -C <worktree> rebase origin/<base branch>`, `git -C <worktree> rebase --onto origin/<parent branch> <parent sha in Base:>` (a stacked unit), `git -C <worktree> rebase --continue` and `git -C <worktree> rebase --abort` (base sync, on the unit's branch)

Level `merge`, units in the merge set:

- `gh pr ready <n> --repo <owner/repo>`
- `gh pr merge <n> --repo <owner/repo> --<method> --match-head-commit <Head sha>` where `<method>` is `squash`, `merge` or `rebase`

## Hard stops

The unit parks and the conductor asks the user. `recommendations` never answers a hard stop.

- Any write not on the launch sheet: a form not listed, a listed form for a level the user did not choose, a push or PR for a `skip` unit, a merge outside the merge set.
- A force-push to a branch the run did not create or adopt.
- Changing a database schema, migrating or deleting data, or removing files or features, unless the launch sheet lists that step for the unit.
- A deploy or release job the run would trigger by hand: a manual CI job, a workflow dispatch, a tag push, a release creation, a deploy command.

## Gate answers

- Fixed answer for a task without approval (`UNAPPROVED` in coder-run-tasks, or a missing approval in coder-tasks): when the unit's requirement asks for exactly that step and the launch sheet lists it under "Steps that can't be undone", the launch approved it. Run `<scripts>/task-run.sh approve <list> <n> "the user approved unit <id> at launch, which asks to <step>"` and log it in `## Decisions`. Any other such step is a hard stop.
- The launch answers cover the ship level and each write the sheet lists. A skill gate that asks to perform a listed write gets yes; log it in `## Decisions`.
- `recommendations` on: every other question and decision, from a chained skill, a worker or the conductor, code-level or not, gets the recommended answer: the skill's own recommended option, else the worker's. Log it in `## Decisions` with the options rejected, and copy it to the PR description. Only `## Hard stops` still stop, and a criterion met only in part in a unit the run would merge (`Kind: criterion`, worker-brief "Questions").
- `recommendations` off: any question the launch answers do not cover parks with its text, options and recommendation (`Kind: question`).

## House rules

- Write every commit message, PR body, issue and comment as the engineer would: no AI attribution, no co-author trailer, no "generated by" line, no tool or model names.
- Use explicit absolute paths in every command. A worker's shell directory resets on every call: `git -C <dir>`, absolute file arguments, `cd <dir> && ...` inside one call.
- Pass `--dir <dir>` to `coder-tasks` and the folder it wrote to `coder-run-tasks`, so neither reads or writes a `TASKS.md` of the session's directory.
- Wait for your own subagents inside your turn: dispatch each with `run_in_background: false`. Ending the turn while one runs loses it.
