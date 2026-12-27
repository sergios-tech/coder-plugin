# Profile format

A profile is one markdown file that holds every project-specific fact the engine needs: where work happens, how it is verified, how it ships, what it may write, where it must stop. The engine holds none of these beyond the few defaults named below. `profiles/default.md` is the reference instance; copy its shape.

- The `## ` headings are exactly the eleven below, in this order. Use `###` for anything finer. The build checker (`check.sh profile`) enforces it.
- The list below is everything the engine reads from a profile. An item marked `default:` may be left out, and the engine then uses that default; every other item is required. A section with nothing to say states `None.` so a gap is visible.
- At launch the conductor checks each section for its required items. A missing one stops the run before the launch question, naming the section.
- Readers: the conductor reads Lanes, Bases and Run folder to schedule units and find runs; Stages for the stage table, the gate commands and the locks; Ship and merge for the ship level, the merge set, existing work, the CI poll and the evidence check; Done transition, Pre-approvable writes and Hard stops for the launch sheet; Gate answers for its own decisions; House rules, which every dispatch brief carries verbatim. Each worker reads the whole file.
- Profile items: what a profile asks the launch sheet's Order section or the final report to show goes in the section it concerns, naming the sheet's or the final report's "Profile items" bullet (such as each main clone's branch before the run and the command that restores it, in `## Lanes`).

## Sections

- **`## Lanes`**
  - The lanes (repositories a unit may change; each unit changes one), and the local clone path of a lane that is neither the starting repository nor one of its siblings.
  - The workspace mode, `main-clone` or `worktree`.
  - The split order: the order in which a source item that names several lanes becomes one unit per lane (coder-loop SKILL.md "Split").
  - Which units run together; what serializes.
  - The repositories that are never lanes, or none. A unit that lands in one is not ready (`lane <name> is never a lane`); the rest of the source runs.
  - Any precondition at dispatch (clean tree), or none.
  - In `main-clone` mode only: the work-in-progress commit message a worker uses before it returns (worker-brief "Clean tree"; such as `<source id> chore(wip): <stage name> in progress`).
  - A lane derivation rule (default: sources.md "Lane", ending at the starting repository).
- **`## Bases`**
  - How a unit's base branch is chosen in its lane, including integration branches, with the read-only commands, and any not-ready reason the rule adds (`several integration branches: <names>`).
  - The branch name pattern.
  - The stacking rule: which blocker a unit may branch from, what its PR/MR targets, how far a stacked unit ships.
  - Several same-lane blockers whose branches do not form a line: at which ship levels the unit can start, and how (default: at `local` from a merge of their branches; at `merge` once all have merged; otherwise not ready, `blockers <ids> run side by side: needs ship=local or ship=merge`).
  - A blocker in another lane (default: the unit waits until that blocker is `MERGED` or done externally). A rule that lets the unit start earlier, on a blocker `SHIPPED` or `CI-PENDING` outside the merge set, keeps the unit out of the merge set (SKILL.md "Ready set").
  - A source field a rule reads that the adapter does not request on its own (default: none; such as Jira's `parent`). The adapter requests it (sources.md).
- **`## Run folder`**
  - The run folder location and its slug rule. It lies outside every git repository.
  - The resume glob that finds its runs.
- **`## Stages`**
  - A table of the worker pipeline, 0 Prepare to 7 Done (worker-brief "Stages" holds the engine's rule for each): stage number and name, what runs (skill or command with arguments), the pass condition, the locks held. A lock may be held for the whole stage or for one step or run inside it (such as a lock around each build or test run of stage 1, and `merge-<repo>` for the merge step); the row says which.
  - How the repository-level gate commands are detected at the base ref; the launch sheet lists them per lane.
  - How the CI configuration's check steps are read at the base ref, so the launch sheet can list each one the gate commands do not cover as `CI only` (default: none). The sheet only lists them; nothing runs them locally until a `gate <lane>: <command>` note (SKILL.md "Arguments") makes one a gate.
  - The quick-check commands of stage 2 (the build or typecheck and the affected tests), run before the first review and after every fix; the full gate commands run at stage 5.
  - A per-file gate rule a worker applies at stage 5 to the files `git diff --name-only <base>...HEAD` lists (default: none).
  - The verify recipe (`--recipe`) when one applies (default: none).
  - Each lock's wait limit (default: 60 minutes).
- **`## Review`**
  - The review step with its arguments, its fix flag (such as `--fix`) used in round 1 only, and how open findings are fixed.
  - The commit message a fix or plan list's header names (worker-brief "Fix path").
  - The bar that blocks (it may tighten worker-brief "Review bar and rounds", never loosen it), the number of rounds (at most five, plus worker-brief's conflict round after each base-sync conflict) and what ends them.
- **`## Ship and merge`**
  - The ship level (fixed, or asked at launch) and what each level does, including a lane held below a level.
  - The units kept Draft, outside the merge set (a stacked unit, a cross-lane rule, a merge-less lane), with the reason the sheet's Ship column shows. This item may sit in `## Bases`, beside the stacking rule.
  - Base sync (worker-brief "Base sync"): the fetch form, the rebase forms (onto the base; a stacked unit `--onto origin/<parent branch>`), the install command a lockfile change re-runs, the post-rebase check (default: the stage 5 gate commands), and the push forms (force-with-lease for a branch already pushed, `--set-upstream` for one never pushed); or the ship step that does all of it and writes worker-brief's counted `base sync: rebase <n>/3` line. The instruction files whose change on the base sends even a clean rebase back to stage 2 and the conflict round, and whose change after the push sends a green PR/MR back to base sync (default: the project's agent instruction files, at any depth).
  - The carry-over proof for a head the ship or merge step rewrites (a squash, a forge-side rebase), when one does.
  - The merge procedure: its lock, the ready write that takes a Draft PR/MR out of Draft, the method per lane, the pin to Head, and how a merge queue checks the base itself. The allowed side effects of a merge.
  - Merge queue of the forge (default: none, the run merges by itself): that it merges, the write that adds a green, ready PR/MR to it, how a PR/MR shows that it left the queue unmerged, and what the unit does then (SKILL.md "Held and merged outside").
  - Open PRs/MRs with their changed files, for the overlap list (default on GitHub: SKILL.md launch step 3, Overlap; other forges without a lookup: `not read`).
  - Pipeline status: the command, its terminal values and the green and red rule (default on GitHub: SKILL.md "CI-PENDING poll", every row `pass` or `skipping` green, any `fail` or `cancel` red unless "Canceled by a merge" there applies), and the poll deadline (default: 120 minutes).
  - The failed-check read: the command that prints the log of a failed check (default on GitHub: `gh run view <run id> --repo <owner/repo> --log-failed`).
  - The flaky rule and its retry write (default: none, so every red is real).
  - The PR/MR read for the conductor's evidence check and the worker's Draft and merged reads in the merge step (default on GitHub: `gh pr view <n> --repo <owner/repo> --json headRefOid,state,isDraft`).
  - The base-changes read for the conductor's instruction check at a green read (SKILL.md "CI-PENDING poll"): the files the base changed since the PR/MR's merge base, and when its list may be incomplete (default on GitHub: `gh api repos/<owner/repo>/compare/<Head sha>...<base branch> -q '.files[] | .filename, (.previous_filename // empty)'`, incomplete at 300 files).
  - Existing work: the rule that tells the run's own work from someone else's and finds work already delivered, and the branch, PR/MR and author lookups (default on GitHub: sources.md "Existing work").
- **`## Done transition`**
  - The source's done transition per source kind, applied by the run, or `None.`
  - For a source item split by repository, which of its units applies the transition and when.
- **`## Pre-approvable writes`**
  - Every write the launch approval may cover, as exact command forms with placeholders, grouped by the ship level that needs them (every level; `pr` and `merge`; `merge` only). Every write a stage, base sync, ship or merge step names is among them. The launch sheet lists these forms; on Approve the conductor copies the groups that apply into `.loop-state.md` `## Approved writes` (state-format.md).
- **`## Hard stops`**
  - What always stops the unit for the user, `recommendations` or not.
- **`## Gate answers`**
  - Fixed answers for named skill gates, among them the approvals that coder-run-tasks asks for (`UNAPPROVED`), and the rule for every other question and decision under `recommendations` on and off; the conductor's own decisions follow it too.
- **`## House rules`**
  - Rules every dispatch brief carries verbatim (attribution, paths, tool limits, read-only repositories).

## Writing a profile

- State forms, not intentions: a command with placeholders, a status value, a path pattern.
- A write absent from `## Pre-approvable writes` is not covered by the launch approval; the worker parks on it (see `## Hard stops`).
- Name a skill by its invocable name; a skill the worker cannot invoke by itself (`disable-model-invocation`) does not belong in a stage.
- Lock names go in the Stages table; the worker holds a lock across the stage, step or run the row names and releases it at its end (worker-brief "Locks").
