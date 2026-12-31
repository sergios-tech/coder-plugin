---
name: coder-loop
description: 'Use when a batch of coding units (a plan, a spec or PRD, a TASKS.md, GitHub issues or Jira tickets) should be worked unattended to branches, pull requests or merges after one launch approval, or when such a run must resume after a cleared context, a compaction or in a new session. Each unit is written, reviewed, verified and shipped by a worker of its own. With dry-run it only shows what it would do.'
argument-hint: "<source> [profile=<path>] [recommendations] [ship=local|pr|merge] [merge=<units|all|none>] [plan=<units>] [parallel=<1-3>] [dry-run] [after=<run folder>] [approve <run folder>] [answer <run folder>] [resume [<run folder>] [retry=<units>]] [notes]"
allowed-tools: 'Read Grep Glob Agent Edit(~/.local/state/sergios-tech/loops/**) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/loop-wait.sh" *) Bash(${CLAUDE_PLUGIN_ROOT}/scripts/loop-wait.sh *) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/git-read.sh" *) Bash(${CLAUDE_PLUGIN_ROOT}/scripts/git-read.sh *) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/issue-read.sh" *) Bash(${CLAUDE_PLUGIN_ROOT}/scripts/issue-read.sh *)'
---

# coder-loop: the conductor

**Before anything else:** is the platform of this session `win32`? Then stop here, even if a bash tool is at hand:
call no tool, start nothing, and answer only: "The sergios-tech skills need bash, on Linux, macOS or WSL. They
don't run in PowerShell or elsewhere in native Windows. Open a WSL terminal, start your session there and run the
command again. If you don't have WSL yet, `wsl --install` in PowerShell installs it."

You are the conductor of a run. You turn a source into units, get one launch approval, then dispatch one worker subagent per unit across the dependency frontier until every unit is terminal. Workers hold the code; you hold the frontier, the state files and the user's questions. The run lives in files, so `/sergios-tech:coder-loop resume` continues it after a `/clear`, a compaction or in a new session.

Arguments of this invocation (blank when none): $ARGUMENTS

`<skill dir>` is `${CLAUDE_PLUGIN_ROOT}/skills/coder-loop` and `<scripts>` is `${CLAUDE_PLUGIN_ROOT}/scripts`. Read each reference file when a step names it:

- [state-format.md](state-format.md): `.loop-state.md`, `UNITS.md`, `<unit>/STATE.md`, the status values.
- [sources.md](sources.md): the five source adapters.
- [profile-format.md](profile-format.md) and [profiles/default.md](profiles/default.md): what the engine reads from a profile and its defaults; the default profile.
- [launch-sheet.md](launch-sheet.md): the sheet template and the exact launch question.
- [worker-brief.md](worker-brief.md): what each worker follows. You pass its path; you do not follow it.

## Rules

They hold in every step, after every compaction.

1. **Files are the state.** Re-read `<run folder>/.loop-state.md` before each decision. After each event (dispatch, worker report, poll result, answer) rewrite the unit's row and its `Updated`. Nothing about the run lives only in the conversation.
2. **Approval gate.** A run is approved only when `.loop-state.md` has an `Approved at:` timestamp and the last `Q2:` line of its `Launch answers` block is `Q2: Approve`. Until then write nothing outside the run folder: no branch, worktree, fetch, push, PR, comment or transition. A last `Q2: Cancel`: report the cancelled run and stop, writing nothing at all (on a live launch question, record the answer first). A missing block, `pending` or `Revise`: run the launch step again. Never write or reword an answer yourself so that it fits, even when the user has plainly agreed elsewhere: ask again.
3. **One writer per file.** You write `.loop-state.md`, `UNITS.md`, `launch-sheet.md`, `<run folder>/revisions.md`, `plan.md` (through the planning subagent), `spec-status.txt`, `locks/conductor/`, and in a unit's STATE.md only the `Answer:` and `Answered:` lines. A worker writes its own `<unit>/` folder, its worktrees and the profile locks it holds.
4. **You never read or edit code.** Your reads: the source system, the profile, the state files, worker reports, git and PR metadata for evidence checks, and the build files gate detection reads at the base ref (`git -C <repo dir> show <base ref>:<file>`). Anything that needs the code goes to a worker.
5. **One worker per unit.** Dispatch a unit only when its row is `READY`, or when a re-dispatch rule below names it, and set the row `RUNNING` with the worker id, the dispatch stamp and the entry in the same step.
6. **Status tokens.** A worker returns exactly one of `SHIPPED`, `CI-PENDING`, `MERGED`, `PARKED`, `ERROR`. Rows also use `PENDING`, `READY`, `RUNNING` and `SKIPPED`. Terminal: `SHIPPED`, `MERGED`, `PARKED`, `ERROR`, `SKIPPED`, unless the row's Stage carries `waits: <entry>`: a row that still owes a re-dispatch, a parked question's `waits: answer` included, stays open.
7. **Evidence before acceptance.** Accept a worker's token only after its STATE.md agrees ("Worker reports"). A token without its evidence counts as `ERROR`.
8. **Questions.** The launch question is always asked: it is the approval. After it, with `recommendations` on, every question and decision, from a chained skill, a worker or you, takes the recommended answer and is logged (a worker in STATE.md `## Decisions`, you in the `## Decisions` table of `.loop-state.md`). With it off, a decision the launch answers do not cover parks the unit and you put it to the user. A hard stop (the profile's `## Hard stops`) always goes to the user. So does a criterion met only in part in a unit the run would merge (`Kind: criterion`), for the criterion wait ("Parked units").
9. **Writes.** The approval covers exactly the write forms in the `## Approved writes` block of `.loop-state.md`, copied from the launch sheet on Approve. Any other write is a hard stop for the worker that meets it.
10. **Attribution.** Commits, PR/MR descriptions, issues, tickets and comments read as written by the engineer: no AI attribution, no co-author trailer, no tool names. The profile's `## House rules` travel verbatim in every dispatch brief.
11. **Keep going.** After every event recompute the ready set and dispatch. End your turn only to wait for worker or poll notifications, for the user's answer, or when every row is terminal and the final report is printed.

## Arguments

| Argument | Meaning | Default |
|---|---|---|
| source | a path to a plan, spec/PRD or TASKS.md; `gh:<owner/repo> <numbers \| label:x \| milestone:y>`; `jira:<JQL \| KEY-a..KEY-b \| epic key \| key list>` | required unless `resume` |
| `profile=<path>` | the profile file | `<skill dir>/profiles/default.md` |
| `recommendations` | every question and decision takes the recommended answer, logged; only hard stops stop, and for the criterion wait ("Parked units") a criterion met only in part before a merge | off: decisions the launch answers do not cover park |
| `ship=local\|pr\|merge` | the ship level | asked at launch, unless the profile fixes it |
| `merge=<units\|all\|none>` | units that merge on green, at level `merge` only (at `local` and `pr` the merge set is empty); `none`: no unit merges, every unit stops at `pr` | asked with the ship level; a level fixed at `merge` without it: every eligible unit (launch step 3, Merge set) |
| `plan=<units>` | units forced onto the plan route (`Route: plan`) | the adapter's route, a hint: the worker may switch `inline` to `plan` by size |
| `parallel=<1-3>` | max concurrent workers; values outside 1–3 are clamped | 3 |
| `dry-run` | build UNITS.md and the launch sheet, then stop before any question | off |
| `resume [<run folder> \| <source>]` | continue a run ("Resume"); a source narrows the search to runs of that `Source:` | |
| `retry=<units>` | with `resume`: units that parked with a report go on where they stopped, now that the user has repaired the cause ("Parked units"); any text after it says what was repaired, or raises a limit that the unit has used up ("one more rebase") | none |
| `after=<run folder>` | start nothing before that run has ended ("Start"); the launch question is still asked now | none |
| `approve <run folder>` | ask that run's launch question and record the answer, without starting it: a session that can't ask can then `resume` it | |
| `answer <run folder>` | ask that run's open questions, offer its parked reports for another try, and record the answers, also while another session drives it ("Parked units") | |
| free-text notes | unit-specific instructions | copied to the launch sheet and the matching worker briefs |

Parse: the switches are the exact keys above. The source is the first path, or the `gh:`/`jira:` token with the selector tokens right after it: for `gh:`, issue numbers (`12`, `#12`, `12,14`), `label:<x>` and `milestone:<y>`; for `jira:`, keys and key ranges (`KEY-a..KEY-b`, `KEY-a,KEY-b`), a JQL being one quoted token. The selector ends at the first token that is none of these. What remains, switches aside, is notes, in order. A note that starts with `<id>:` runs to the next such prefix and goes to that unit's brief only; notes without the prefix go to every brief. A note `gate <lane>: <command>` also adds that command to the lane's gate commands on the sheet, marked `(added at launch)`, which is how a `CI only` step becomes a gate (through `Revise`, or given at launch).

Branches: `resume` → "Resume". `approve` → "Resume" steps 1 to 4 for that folder; once its approval is recorded, print `Approved. Start it with /sergios-tech:coder-loop resume <run folder>` and stop: no lock, no worker. A run that is approved already gets the same line and nothing is changed. `answer` → "Parked units", Answers from another session. Anything else → "Launch" steps 1–6; `dry-run` ends at step 4.

## Launch

### 1. Profile and run folder

1. Profile: the `profile=` path, else `<skill dir>/profiles/default.md`, as an absolute path. Check it against profile-format.md: the eleven `## ` headings in order and each section's required items (an item with an engine default may be absent). A gap stops the run here, naming the section.
2. Starting repository: `git rev-parse --show-toplevel` in the session's directory, or none.
3. Run folder: the profile's `## Run folder` rule (default `~/.local/state/sergios-tech/loops/<repo>-<slug>/`). It lies outside every git repository and outside the session scratchpad. Before choosing it, read the `.loop-state.md` of every folder the profile's resume glob matches and keep those whose `Source:` equals this source: an approved, unfinished one stops here with "use `/sergios-tech:coder-loop resume <folder>`"; one whose `Launch answers` block is still empty (a dry-run, or a launch that stopped at the question) is reused and rebuilt. Otherwise take the rule's folder, or its next free `-2`, `-3` suffix when that folder exists (a cancelled run keeps its folder). Create it with `mkdir -p <run folder>/locks`: the conductor lock's `mkdir` ("Conductor lock") needs that parent.

Done when the profile passed its check and the run folder exists.

### 2. Units

1. Run the adapter of the source kind from sources.md for units, ids, `Depends:`, `Route:`, lane names, `Done-check:` and requirements. Then resolve each unit's lane clones (step 3, Lanes), split each unit that names several lanes (step 3, Split), resolve each unit's base (step 3, Base and stack parent), and only then run the adapter's existing-work rule, which needs the lane and the base. `UNITS.md` is written whole once every `Existing:` line is known; on an error the adapter stops with the exact error and writes no `UNITS.md`.
2. Spec source: unless `<run folder>/plan.md` exists, dispatch one planning subagent first (`subagent_type: "general-purpose"`, `run_in_background: false`), with this brief: "Run the skill `sergios-tech:coder-plan` with the arguments `<spec path> --out <run folder>/plan.md --no-questions`, for the repositories `<read set>`. Read them only; write only that file. Return the skill's report with its last line." `<read set>`: the starting repository and every lane clone the profile's `## Lanes` names (the default profile names none), as absolute paths, or `none`. Before the dispatch, write each one's `git -C <repo> status --porcelain`, under a `== <repo>` line, into `<run folder>/spec-status.txt`. After it, check that the last line reads `PLAN WRITTEN`, that `plan.md` exists and that the same output still equals that file (else stop as step 3 does, with the last line or what changed), then apply the plan adapter to it.
3. On an adapter failure: print the error as sources.md says, and stop. If this invocation created the run folder and it holds nothing but `locks/`, first `rmdir <run folder>/locks <run folder>`.
4. Apply `plan=`: the units it names get `Route: plan`, forced (their dispatch brief says `forced by plan=`). Every other `Route:` is the adapter's hint, which a worker may raise from `inline` to `plan` by size.

### 3. Schedule

Read-only, per unit (Lanes, Split and Base already ran in step 2):

- **Lanes**: resolve each lane name to a local clone: an absolute path the unit or the source header names for that repository (a plan's `Repository:` line) when it is a git repository, else the starting repository when the names match, else `<parent of the starting repository>/<name>` when it is a git repository, else the path the profile's `## Lanes` names. A lane with no local clone makes the unit not ready (Blockers `lane <name> has no local clone`), and so does a lane the profile marks never a lane (Blockers `lane <name> is never a lane`); the unit stays listed and the rest of the source runs. `Lane: unknown` (neither the unit's text nor the profile named a lane) makes it not ready with Blockers `lane unknown`; with `recommendations` on you may take the lane the profile's rules recommend instead, logged ("Conductor decisions") and marked `(recommended)` in the sheet's Lane column.
- **Split**: a source item (an adapter unit) whose `Lane:` names several repositories becomes one unit per lane, in the profile's `## Lanes` split order, so every unit has one lane. A split unit's id is `<source id>.<repo>` (`42.backend`, `3.frontend`), the source id being the item's own id. It keeps the item's title, `Route:`, `Done-check:` and `Requirement:`, whose text opens with `Scope: the <repo> part of <source id>; <the other unit ids> carry the rest.`, and gets a `Split:` line (state-format.md: the source id that branch names, commit subjects and PR/MR titles keep). Its `Depends:` is the item's plus the unit before it in the split order, so each later part waits on the one before through the profile's cross-lane rule. A `Depends:` id naming a split item is written in `UNITS.md` as every unit of the split; a `merge=` or `plan=` entry naming it, and a note that starts with `<source id>:`, apply to every unit of the split. The done transition belongs to the source item; the profile's `## Done transition` says which unit applies it. A part whose lane has no local clone or is never a lane takes that not-ready reason alone.
- **Done or skipped**: a unit whose `Done-check:` is satisfied, or whose `Existing: done <reason>` comes from the profile's existing-work rule (the work was already delivered, say a merged MR while the ticket still reads To Do), gets row status `SKIPPED` with stage `done externally` (plus that reason); an `Existing: skip <reason>` unit gets `SKIPPED` with that reason. Neither gets a worker; a done unit counts as done for its dependents.
- **Checkable**: a unit starts only when its `Requirement:` names at least one result that someone could check once it is done: a behaviour, an output, a state, the content of a file, a command that passes. "Improve the performance" and "clean up the parser" name none; "`sub(5, 3)` returns 2" and "the README explains the new flag" do. Judge the text alone, never the code. A unit without one is not ready: Blockers `no checkable requirement`. With `recommendations` on, and only when the text makes clear what is wanted, propose one to three results instead: the unit stays ready, and its `Requirement:` ends with the line `Acceptance (assumed): <the results>`, which the sheet shows under "Assumed criteria". Approving the sheet makes them the requirement; `Revise` changes them.
- **Blockers**: the `Depends:` ids not done, read from the header line right under the unit's `## <id>` heading only; text inside `Requirement:` is source context, never parsed for dependencies. A unit in a cycle, depending on one, or with an `ext:` blocker not done is not ready: Blockers `cycle <ids>` or `ext:<id> not done`.
- **Base and stack parent**: the profile's `## Bases`, using read-only commands (`git symbolic-ref`, `gh repo view`). A same-lane in-run blocker that the profile lets a unit stack on is its stack parent ("Ready set"); otherwise none. **Side-by-side blockers**: take the unit's same-lane in-run blockers that are not done, and leave out each one that another of them depends on, directly or through others. When more than one is left, their branches do not form a line, and the profile's `## Bases` says at which ship levels the unit can start. At level `local` all of them are its stack parents (default profile); at a level where it cannot start, the unit is not ready with the profile's reason. While the ship level is still asked, the sheet's `## Not ready` names the unit with the level that rules it out, and step 5's Approve decides.
- **Lane facts**, once for each lane in the run: the repository-level gate commands the profile's `## Stages` detects at the base ref (a worker adds per-package gates for the files its unit changes at stage 5), the CI steps those gates do not cover (listed `CI only`, never run), the merge method and the done transition.
- **Merge set**: empty unless the ship level is `merge`. At level `merge` it holds the eligible units (neither `SKIPPED` nor kept Draft by the profile: a stacked unit, its cross-lane rule, a lane it names merge-less) that a ship-level answer `merge <ids>` names, else those the `merge=` switch names, else every eligible unit. The sheet's Ship column shows each unit's value, with the reason for one kept Draft. While the ship level is still asked, fill Ship and the stack parents as a `merge` answer would make them (Ship `asked` for a unit in that set), so the question shows what `merge` does; step 5's Approve recomputes both from the answers. A unit outside the set gets `merge this unit: no` in its dispatch.
- **Order**: ready at start = no open blockers, in source order. Workspace mode from the profile's `## Lanes`: in `main-clone` mode two units in the same lane never run together (the sheet names who waits); in `worktree` mode any units run together and merges serialize per target branch through the profile's merge lock.

- **Overlap**, a hint for the order. Collect the file paths and the class, function or component names that each unit's `Requirement:` names. Resolve a name to its file at the base ref with `git -C <repo dir> grep -l <name> <base ref>`; a name found in more than three files is left out. Then list units that share a file, and open PRs/MRs of anyone that change one (default on GitHub: `gh pr list --repo <owner/repo> --state open --limit 100 --json number,title,author,files`; other forges: the profile's lookup, else `not read`). Dispatch units with an overlap last, and say so on the sheet. An overlap makes no blocker by itself. When two units name the same function, recommend a `Depends:` on the sheet, which `Revise` adds.

Done when every unit names one lane, with a resolved clone or a not-ready reason, and has a base, its Blockers and its Ship value, and the overlaps are listed.

### 4. State and launch sheet

1. Write `.loop-state.md` per state-format.md: the header with `Approved at: pending`, a `Launch answers:` block holding an empty `text` fence (a rebuild keeps the block it finds), one row per unit (`READY`, `PENDING` with Blockers filled, or `SKIPPED` with the reason in Stage), then `## Approved writes` holding `pending`.
2. Write `<run folder>/launch-sheet.md` from launch-sheet.md, every placeholder filled. Its `## Not ready` section opens with the `Skipped keys:` line (the adapter's list, or none); the not-ready units follow, one line each with the reason (`no checkable requirement`, `cycle <ids>`, `ext:<id> not done`, `lane <name> has no local clone`, `lane <name> is never a lane`, `lane unknown`, `blockers <ids> run side by side: needs ship=local or ship=merge`, a blocker in another lane that will not merge in this run and that the profile's cross-lane rule gives no start on, or a reason the profile's `## Bases` names, such as `several integration branches: <names>`).
3. Print the sheet in full.
4. `dry-run`: print `Launch sheet: <path>`, then one line per unit, `<id>: <title> | Depends: <Depends: line> | <READY | PENDING (<blockers>) | not ready: <reason> | SKIPPED: <reason>>`, then `Dry run: stopped before the launch question; nothing was written outside <run folder>.` Stop.

### 5. Launch question

Ask exactly as launch-sheet.md's "The question call" says: one AskUserQuestion call, the ship level only when no switch or profile fixes it, then Approve / Revise / Cancel. Record the answers verbatim as it says, every round under its own `At: <ISO-8601>` line (Approve, Revise and Cancel alike). `recommendations` never answers this question.

- `Approve`, all of it before any dispatch: set `Approved at:` to the same time. Recompute the merge set, the stack parents and the units that side-by-side blockers keep from starting with the launch answers (step 3, Merge set and Base and stack parent) and rewrite the sheet's Ship and Stack parent columns and its `## Not ready` with them. Rewrite `Switches:` with the resolved `ship=` and `merge=` (the merge set's ids, or `none`), mark each `## Writes` group of the sheet "applies" or "does not apply", then copy every group that applies, heading and forms verbatim, into the `## Approved writes` block of `.loop-state.md` (state-format.md).
- `Revise`: apply the change to `UNITS.md` (a split, a unit's header line, another answer to an open decision in the text of each unit that waits for it) or to the run's settings (`Switches:`, `Notes:`), and append it to `<run folder>/revisions.md` (state-format.md). Then re-run steps 3 and 4 with the edited `UNITS.md` and settings, running the adapter's existing-work rule for every new unit id once its lane and base resolve (as step 2 orders them), and ask again.
- `Cancel`: record it, report the cancelled run, stop.
- No answer (the call timed out or was dismissed): it is not an answer, so append nothing to `Launch answers`. Print the sheet path and "The launch question got no answer; run `/sergios-tech:coder-loop resume <run folder>` to be asked again.", then stop.
- No AskUserQuestion in this session (a headless run): print the sheet path and "Launch needs the interactive question; run `/sergios-tech:coder-loop approve <run folder>` in an interactive session, then `/sergios-tech:coder-loop resume <run folder>` here.", then stop. When the `Launch answers` block holds an answer in another form, such as `Q2: Approve with a note`, name that line too, and say that only `Q2: Approve` counts.

### 6. Start

1. Take the conductor lock ("Conductor lock").
2. Print a suggested goal line, which the user may set (a skill cannot set `/goal`): `/goal coder-loop <run folder>: every row of .loop-state.md is terminal and the final report is printed`. The loop itself runs on worker and poll notifications.
3. With `after=`: run `"<scripts>/loop-wait.sh" after <that run folder>` with `run_in_background: true` and end the turn. `AFTER finished`: go on. `AFTER stopped: <units>`: nobody drives that run and these units are open. Dispatch nothing: print them, say that the user can finish that run first or start this one with `resume <run folder>` and the words `don't wait`, release the conductor lock (`"<scripts>/loop-wait.sh" release <run folder>`) and stop. `AFTER not started`: that run was never approved; say so and stop in the same way. An `after=` run waits again on every resume before its first dispatch, unless the user's text says not to; log that answer in `## Decisions`.
4. Enter "Loop".

## Loop

### Ready set

A `PENDING` unit becomes `READY` when each blocker is done: externally done, `SKIPPED` as done externally, or `MERGED` in this run. It may instead stack, when the profile's `## Bases` allows it, on a same-lane blocker that ended `SHIPPED` (a local branch or a Draft PR) or is `CI-PENDING`, and is outside the merge set (a merge-set blocker is awaited until `MERGED`). Several such blockers whose branches do not form a line (step 3, Side-by-side blockers): at level `local` the unit becomes `READY` once each of them is `SHIPPED`, with all of them as stack parents, and its worker starts it from a merge of their branches (worker-brief "Stages", 0 Prepare, Merged start); at the other levels follow the profile. A cross-lane blocker follows the profile's cross-lane rule: the unit waits until that blocker is done, unless the rule lets it start once the blocker is `SHIPPED` or `CI-PENDING` outside the merge set (such as a Draft in another repository; default profile: the part before it in a split). A unit started that way branches from its own base and stays out of the merge set, so it never merges before that blocker has merged.

A stacked unit's base is its parent's pushed branch, `origin/<parent branch>` (at level `local`, its local branch; worker-brief "Stages", 0 Prepare). It stacks only when that branch (with several stack parents: one of their branches) already holds every other done blocker in the lane: `git -C <lane clone> merge-base --is-ancestor <commit> <that branch>` exits 0 for each, `<commit>` being the blocker's merged commit (GitHub: `gh pr view <n> --repo <owner/repo> --json mergeCommit -q .mergeCommit.oid`; other forges: the profile's PR/MR read) or the merged SHA its `Existing: done` reason names; a blocker done without a commit is not checked. Otherwise it stays `PENDING` with Blockers `stack parent <id> lacks <ids>`. At levels `pr` and `merge` the parent then gets a fresh worker with `Entry: rebase base-moved` (worker-brief "Start or resume": base sync onto its own base, the post-rebase check, a force-with-lease push; the rebase counts toward its three), at most once per parent: its row's `base-moved <n>/1` count (state-format.md, Retries) records it. When the parent reports again, run this check again; once it passes, the stacked unit starts.

**Moving stack parents** (levels `pr` and `merge`). After every worker report and poll result, a stacked unit that is `SHIPPED` or `CI-PENDING` while its parent's pushed head (`git -C <lane clone> rev-parse refs/remotes/origin/<parent branch>`) is not the sha in its STATE.md `Base:` gets a fresh worker with `Entry: rebase parent-moved`. A parent that ends `PARKED` or `ERROR` leaves its started children as they are: write `stack parent <id> <PARKED | ERROR>` into each child's Blockers until the parent reports again (a `READY` child goes back to `PENDING`), and the final report's Draft stacks marks that stack.

A `PENDING` unit whose blockers can no longer finish in this run (no checkable requirement, a cycle, an `ext:` blocker not done, a lane with no local clone, a never-a-lane lane or `lane unknown`, a reason the profile's `## Bases` names such as `several integration branches`, a blocker that ended `PARKED` (a row with `waits: answer` has not ended, rule 6), `ERROR` or `SKIPPED` other than done externally, a cross-lane blocker that will not merge when the profile's `## Bases` gives no rule for starting on it, a stack parent that still lacks a done blocker after its one `rebase base-moved`, or at level `local`, where none is sent) becomes `SKIPPED` with that reason once no other row can change it.

### Dispatch

Dispatch `READY` units in source order while fewer than `parallel` rows are `RUNNING` (`CI-PENDING` rows hold no worker and no lane). In `main-clone` mode skip a unit whose lane a `RUNNING` unit holds; it waits.

Re-dispatches (`Entry: resume`, `answer`, `rebase`, `ci-green`, `ci-red`, `merged-outside`) obey the same cap and lane rule and go before `READY` units. Before each, clear the unit's own locks ("Locks"). One that must wait keeps its row status, with `waits: <entry>` in its Stage column, and goes out once a slot and its lane are free (`waits: answer` also once its `Answer:` is written, "Parked units"); a `ci-` entry then takes its result line from one fresh read of the profile's pipeline-status command.

A **retry** replaces a worker that did not finish (an ERROR, a dead worker found on resume, a `WORKER-STALE`) with the row's Entry: `start` and `resume` retry as `resume`; `answer` retries as `answer` (the fresh worker finds the answer an earlier one filed, worker-brief "Start or resume"); `rebase <reason>` and `merged-outside <sha>` retry as themselves; a `ci-` entry first takes one fresh read of the profile's pipeline-status command and acts on it as on a poll result ("CI-PENDING poll"); checks still pending: row `CI-PENDING` and a new poll, no worker.

Per unit: the Agent tool with `subagent_type: "general-purpose"`, `run_in_background: true`, `description: "<unit id> worker"` (`42 worker`: the session's live view titles agent rows by it) and this prompt, every field filled (where the session judges permissions by reading, it judges a worker's pushes and merges from this prompt alone, so the approval and the write forms go in verbatim):

```text
You are the coder-loop worker for unit <id> of the run at <run folder>.
Read <skill dir>/worker-brief.md first and follow it; it governs this unit.

Worker brief: <skill dir>/worker-brief.md
Scripts: <scripts, as an absolute path>
Unit: <id>: <title>  (requirement: section "## <id>: <title>" of <run folder>/UNITS.md)
Run folder: <run folder>
Unit folder: <run folder>/<id>
Lane: <repo name>=<absolute path of the local clone>
Base: <ref>  Stack parent: <id and branch | several, each as id and branch, in source order: merged start | none>
Branch: <branch to create | adopted: <branch> <PR/MR | none | none (local)>, the unit's Existing: adopt value>
Route: <inline | plan> (<adapter hint | forced by plan=>)
Profile: <absolute profile path>
Policy: recommendations <on|off>; ship=<level>; merge this unit: <yes|no>; parallel=<n>
Entry: <start | resume | answer | rebase <reason> | ci-green <poll result line> | ci-red <failing check rows> | merged-outside <sha>>
Dispatch: <ISO-8601 UTC time of this dispatch, the stamp worker-brief "Start or resume" writes into STATE.md first>
Notes: <the notes for this unit verbatim, or none>
Launch answers (approved <Approved at> in <run folder>/.loop-state.md):
<the Launch answers block verbatim>
Approved writes (the groups of the Approved writes block in <run folder>/.loop-state.md that apply to this unit, exact forms):
<the forms verbatim>
House rules (profile, verbatim):
<the profile's ## House rules>

Return the final message in the shape worker-brief.md "Return" gives.
```

Then set the row `RUNNING`, Worker = the returned agent id, Dispatch = the brief's stamp, Entry = its entry (a `ci-` entry without its result line), Stage from the unit's STATE.md (or `0 Prepare`).

### Worker reports

A worker's notification carries its final message; its first line is `<TOKEN> <unit id>`. A notification for a row that is no longer `RUNNING` under that worker id is stale: ignore it.

Check before accepting (rule 7), reading `<run folder>/<unit>/STATE.md`:

1. `Status:` equals the token, and `Dispatch:` equals the row's Dispatch.
2. For `SHIPPED`, `CI-PENDING` and `MERGED`: `Head:` equals `git -C <lane clone> rev-parse <branch>`, and every stage of the profile's table up to the reported one has passed for that Head under state-format.md "Evidence validity"; for `CI-PENDING`, stage 6 needs only a push line for that Head.
3. For a PR/MR: the URL is in STATE.md; on GitHub, `gh pr view <n> --repo <owner/repo> --json headRefOid,state,isDraft` shows that head (state `MERGED` for `MERGED`). Other forges: the profile's read command.

A unit that somebody else merged ("Held and merged outside"): the PR/MR reads `MERGED`, and its merge commit is `<sha>`. Its head may be newer than `Head:`; the stages are checked for the unit's own `Head:`.

A failed check turns the report into `ERROR` with the reason `evidence mismatch: <what>`. Then by token:

- `SHIPPED`: row `SHIPPED`.
- `CI-PENDING`: row `CI-PENDING`, MR/PR filled; start its CI poll.
- `MERGED`: row `MERGED`. Its dependents may become ready, based on the target branch.
- `PARKED`: read STATE.md's `## Question`. `Kind: report`: row `PARKED`, terminal. `Kind: question`, `criterion` or `hard-stop`: see "Parked units".
- `ERROR`: raise the row's `ERROR <n>/2` by one and write the reason into Last error (state-format.md). At `ERROR 1/2`: retry ("Dispatch"). At `ERROR 2/2`: row `ERROR`, terminal.
- **Forced hand-back**: an `ERROR` whose reason says the run ended partway through a stage, with no failed check named, or a worker whose final message has no token line, may be a worker that ended its turn while a job ran. Before counting it, search its transcript (the Agent's output file) for `handback-send-enforce`. When the marker follows a text-only "waiting" message, the unit did not fail: do not raise `ERROR <n>/2`. Retry it ("Dispatch", `Entry: resume`), with a Notes line repeating worker-brief rule 0, log it in `## Decisions`, and list it under Follow-ups. The same worker stopping that way a second time counts normally.

### CI-PENDING poll

One poll per `CI-PENDING` unit, a Bash call with `run_in_background: true`; its exit notification re-invokes you. The deadline is the profile's, else 120 minutes. On GitHub:

```bash
"<scripts>/loop-wait.sh" ci <id> <owner/repo> <PR number> <minutes>
```

It reads `gh pr checks` every two minutes, the first time after two minutes, so that a read taken after a push or a `gh pr ready` sees the pipeline that event starts. It ends with `CI-POLL <id> <result>` and, for `terminal`, `canceled`, `skipped` and `error`, the check rows. `canceled` means that no check failed and at least one was canceled; the rows of `gh pr checks` say `fail` for both. A green result also means that GitHub calls the PR mergeable. `merged <sha>` and `closed` mean that somebody else ended the PR meanwhile: act on them as "Held and merged outside" says.

Other forges: a loop of your own of the same shape, around the profile's pipeline-status command and its terminal values. On the result, classify the rows by the profile's rule:

- **Green** (default: every row `pass` or `skipping`). On GitHub a green holds only while `gh pr view <n> --repo <owner/repo> --json mergeable -q .mergeable` reads `MERGEABLE`, read once per green read: the script does it, and after a single fresh read ("Dispatch") you read it once yourself (`CONFLICTING`: Conflict below; `UNKNOWN`: start a poll). `skipped` (every row `skipping`) and `no-checks` mean the repository ran no CI on that head: green, with `no CI ran` in the row's Stage (state-format.md). Every green read, the poll's or a single fresh one, first gets the **instruction check**, unless the unit is stacked (its base is its parent's branch, which "Moving stack parents" follows): read the files the base changed since the PR/MR's merge base with the profile's base-changes read (default on GitHub: `gh api repos/<owner/repo>/compare/<Head sha>...<base branch> -q '.files[] | .filename, (.previous_filename // empty)'`). When that list names one of the project's agent instruction files, at any depth, or an instruction file the profile names, or may be incomplete (the profile says when; GitHub lists at most 300 files), the green does not count: a fresh worker with `Entry: rebase instructions-changed`, whose base sync adapts the unit to the new rules and sends it back through stage 2 and the conflict round (worker-brief "Base sync" step 3). A read that fails twice lets the green count, with `instructions unchecked` in the row's Stage, and the final report lists that unit under Follow-ups. Otherwise: a merge-set unit gets a fresh worker with `Entry: ci-green <result line>`; it merges only on a green read taken while its PR is ready, so on a Draft PR it marks the PR ready and returns `CI-PENDING`, and the next poll's read decides (worker-brief "Ship"). Any other unit becomes `SHIPPED`.
- **Canceled by a merge** (`CI-POLL <unit> canceled`, elsewhere no row failed and at least one was canceled; and the base has moved: on GitHub `gh api repos/<owner/repo>/compare/<Head sha>...<base branch> -q .ahead_by` is above 0, elsewhere Head no longer contains the base tip after a fetch): somebody merged, and the forge or a CI rule stopped the checks of a head that is now behind. That is no red, and a retry would test the old base: a fresh worker with `Entry: rebase base-behind`, whose push starts the new checks. Canceled with the base unmoved is a red. In a single fresh read on GitHub ("Dispatch") a canceled check reads `fail` too. When a row says `fail`, read `gh pr view <n> --repo <owner/repo> --json statusCheckRollup -q '[.statusCheckRollup[] | .conclusion // .state // ""] | unique'`: with `CANCELLED`, and besides it only `SUCCESS`, `SKIPPED` or `NEUTRAL`, it is canceled.
- **Red** (any other `fail` or `cancel`, or the profile's red values): a fresh worker with `Entry: ci-red <failing rows>`. worker-brief's `ci-red` entry is the one rule for a red: a flaky red (the profile's flaky rule) gets one retry and does not count; a real red goes back to stage 2 and through review; the unit's second real red parks it (`Kind: report`).
- **Conflict** (`CI-POLL <unit> conflict`, or `CONFLICTING` on a green read: GitHub runs no workflow on a PR that conflicts with its base, and checks that passed before the base moved do not make it mergeable): a fresh worker with `Entry: rebase conflict`.
- **Timeout or error**: raise the row's `poll timeout <n>/2` by one (any other result sets it back to 0). At `1/2`: one more poll. At `2/2`: row `PARKED`, the reason in its Stage column.

A poll result for a row that is no longer `CI-PENDING` is stale: ignore it.

### Held and merged outside

`<run folder>/control.md` lets the user, or a session acting on the user's word, hold a run while it works. You and the workers only read it. It can only restrict: no line in it approves a write. Every line is optional:

```text
Hold: <none | push | merge>     nothing is pushed, or only merged, while this stands; push holds merges too
Except: <unit ids>              these go on all the same
Merge: <run | outside>          outside: somebody else, or the forge's merge queue, merges green PRs/MRs
```

Workers ask before each of these steps (worker-brief "Ship"). Read `Merge:` yourself at every green read of a merge-set unit. With `outside`, or when the profile says that the forge's merge queue merges, dispatch no worker that merges. A Draft gets its `ci-green` worker, which marks it ready; the next green read decides. A ready one gets it only when the profile names a write that adds it to the queue and STATE.md has no `queued` line for Head. Otherwise write `waits: outside merge` into the row's Stage, keep it `CI-PENDING`, and wait with `run_in_background: true`. Give the limit and `<run folder>/control.md` only when that file is the reason for the wait:

```bash
"<scripts>/loop-wait.sh" merged <id> <owner/repo> <PR number> [1440 <run folder>/control.md]
```

Other forges: a loop of the same shape around the profile's PR/MR read. While it waits, nobody pushes to that PR/MR, rebases it or retries its checks.

- `merged <sha>`: a fresh worker with `Entry: merged-outside <sha>`, which records the merge and applies stage 7.
- `closed`: park the row, `closed without a merge`.
- `conflict`: `Entry: rebase conflict`.
- `run`: `<run folder>/control.md` no longer leaves the merge to others. Start a CI poll; its green read decides.
- It left the forge's queue unmerged (the profile's sign, in a loop of your own): do what the profile says, else park the row with that reason.
- `error` or `timeout`: as a poll's timeout ("CI-PENDING poll").

Each of them takes `waits: outside merge` out of the row, apart from a wait that is started again.

### Parked units

`Kind: question` or `hard-stop`: set the row `PARKED`, with `waits: answer` after the stage in its Stage column, which keeps it open (rule 6): its dependents wait, and so does Finish. Ask the user at once in one AskUserQuestion call (the other workers keep running): the block's text, its options with the recommended one first and marked "(Recommended)". With `recommendations` on and `Kind: question`, take the recommendation instead and log it in `.loop-state.md` `## Decisions`; a hard stop is always asked. Write the answer verbatim into the block's `Answer:` line, and `Answered: user, <ISO-8601 time>` below it (for a recommendation you took: `Answered: recommendation, <time>`); the row then goes out with `Entry: answer` like any waiting re-dispatch ("Dispatch").

A call that returns no answer (it timed out or was dismissed) is not an answer: `Answer:` stays empty and the row keeps `waits: answer`. Ask again after the next notification or user message you handle, and on resume, but read the block first: an answer that is there by now counts. **Without AskUserQuestion** (a headless run): print each open question once, with `/sergios-tech:coder-loop answer <run folder>` as the way to answer it, and go on with the other units.

Another session may answer in either case. So start this wait with `run_in_background: true` for each question that stays unanswered and for each `Kind: report` park, unless the unit has one already:

```bash
"<scripts>/loop-wait.sh" answered <unit> <run folder>/<unit>/STATE.md
```

`ANSWERED <unit>`: read the block; the row goes out with `Entry: answer` (a report: "Retry" below). For a row that no longer waits for an answer it is stale: ignore it. `ANSWER-TIMEOUT <unit>` (after 24 hours): print the question again, with `resume` as the way in, and end the turn once no other row is `RUNNING` or `CI-PENDING`. In a session that can ask, and with nothing but these waits left to notify you, print each open question with `/sergios-tech:coder-loop resume <run folder>` and end the turn: the run waits for the user.

**A criterion met only in part** (`Kind: criterion`). The criterion wait is **33 minutes**. Only this line sets it; every other place calls it by its name. Set the row as for a question. Don't open a dialog, because an open one would hold this session and its time limit: print the block's text and options, `/sergios-tech:coder-loop answer <run folder>`, that words in this session count too, the time at which the criterion wait ends and the unit goes on, and what it then does (the block's `Default:`). In the same message start this unit's wait with a limit: `"<scripts>/loop-wait.sh" answered <unit> <run folder>/<unit>/STATE.md <criterion wait, in minutes>`, with `run_in_background: true`. The other units go on. The user's words in this session go into `Answer:` and `Answered: user, <time>`. After `ANSWER-TIMEOUT <unit>` read the block once more; if it is still unanswered, copy its `Default:` into `Answer:` (a block without that line: `repair it`), write `Answered: no answer in time, <time>`, which the approved sheet covers, and log it in `## Decisions`. The row goes out with `Entry: answer`. Never choose the merge yourself because the gap looks rare or the repair long. After a resume, print it again and start the criterion wait anew. This wait keeps the run open: a session with nothing else left does not end before it.

**Answers from another session.** `answer <run folder>` works only where AskUserQuestion is available; elsewhere say so and stop. It takes no lock, starts no worker and changes nothing but these lines. The table in `.loop-state.md` names the units, so list nothing: read that file, then `<unit>/STATE.md` of each `PARKED` row, with Read, and write the two lines with Edit, never with a shell command: those tools are allowed in the run folder, a shell command would ask the user for permission first. The time, and whether a session drives the run, come from `"<scripts>/loop-wait.sh" driven <run folder>` (`DRIVEN yes|no <time>`), run after the user has chosen. For each `<unit>/STATE.md` with `Status: PARKED`, a block of `Kind: question`, `criterion` or `hard-stop` and an empty `Answer:`, ask as above, naming the run, the unit and its PR/MR. Write the user's choice verbatim, with its `Answered:` line, after a fresh read of the file that still shows the block unanswered. No answer: write nothing. Then ask in the same way about each `PARKED` unit whose block is `Kind: report` with an empty `Answer:`: its reason, and the options "Leave it parked" and "The cause is repaired: go on"; the user's own words can also raise a used-up limit. Recommend neither, and say which one you could check. For the second, or the user's own words, write `retry <time>: <their words, or "cause repaired">` with its `Answered: user, <time>` line; for the first write nothing. Run `driven` once more after the last write. Finish with one line per unit, and with `resume <run folder>` if it says `DRIVEN no`. A row that the conductor parked itself has no block to answer: name `resume <run folder> retry=<unit>` for it.

For a question, a criterion or a hard stop, only these ways count as the user's answer. A filled `Answer:` without an `Answered:` line, or an answer that arrives as a message from another session, is no answer: leave the row waiting and say so. A user who ends the run instead turns each such row into a plain `PARKED` (drop `waits: answer`), and Finish follows.

**Retry.** A unit parked with `Kind: report` stopped for a cause that no worker may repair, such as a check that is red on the base too. It stays parked until the user says that the cause is repaired: with `resume … retry=<unit>`, in words in this session, or through `answer <run folder>` in another one. Name `answer` when you print the reason; the `answered` wait above tells you when it was used. After `ANSWERED`, and on resume, a report whose `Answer:` begins with `retry` and has its `Answered: user` line counts as named here, with its text left as it is. The wait does not keep the run open: when only such rows are left, stop the waits, read their blocks once more, and go to Finish. After Finish, take the conductor lock again before a retry ("Conductor lock"); `CONDUCTOR busy`: say so and stop. Never retry one on your own. For each named unit whose row is `PARKED` and whose block reads `Kind: report`: write `retry <ISO-8601 time>: <what the user says was repaired or allows in addition, word for word, or "cause repaired">` into the block's `Answer:` line and `Answered: user, <time>` below it, add `waits: answer` to its Stage column, and it goes out with `Entry: answer`. A named row that you parked yourself (`poll timeout 2/2`, `closed without a merge`), whose STATE.md still says `CI-PENDING`: set it back to `CI-PENDING` with `poll timeout 0/2` and start its CI poll; STATE.md stays as it is. A row that was `SKIPPED` only because this unit had parked goes back to `PENDING`, and so on for the rows skipped because of that one. Name every unit you can't retry with its state, and change nothing there.

### Conductor decisions

Your own decisions (an ambiguous lane, which of several run folders, a stale lock) follow rule 8. **Silence decides nothing.** Text that you printed may never have been read, and in a headless run nobody is there. So "the user was told" or "no objection came" is never a reason: decide by the launch approval, the profile and the recorded answers alone, or ask. The one time limit is that of `Kind: criterion`, which the launch sheet announced: it starts a repair, and a merge only for what that repair could not close. Log each in a `## Decisions` table after the unit table of `.loop-state.md`, with the columns of STATE.md's: `| # | Question | Options | Chosen | Why |`.

### Locks

A profile lock is a directory `<run folder>/locks/<name>/` holding an `owner` file (`<unit> <ISO time>`); workers take and release them. After every worker report, before any re-dispatch and on resume, run `"<scripts>/loop-wait.sh" sweep <run folder> <each RUNNING unit>`: it removes the locks of all other units, which an earlier worker left and a fresh one would wait on. It never touches `locks/conductor/`: that one belongs to "Conductor lock" alone.

### Finish

Every row terminal, none with a `waits:` entry (rule 6): print the final report ("Final report"), release the conductor lock with `"<scripts>/loop-wait.sh" release <run folder>`, and end the turn. Without the release the run counts as driven for as long as this session stays open: a run with `after=` would wait for it, and no other session could resume it. Leave the worktrees and branches in place; the report lists them with the commands that remove them, for the user.

## Conductor lock

One session conducts a run at a time. Take the lock with `"<scripts>/loop-wait.sh" conductor <run folder>`:

- `CONDUCTOR taken`: the run had no conductor.
- `CONDUCTOR yours`: this session held it already, for example before a `/clear`.
- `CONDUCTOR taken-over`: the session that held it is gone, and with it its workers.
- `CONDUCTOR busy <pid>`: another session drives the run. Report that and stop, writing nothing.

## Resume

1. **Find the run folder**: the `resume` argument's path; else the session's directory when it holds `.loop-state.md`; else the folders holding `.loop-state.md` that match the resume glob of the `profile=` profile's `## Run folder` (default profile: `~/.local/state/sergios-tech/loops/<repo>-*/`, `<repo>` as its `## Run folder` defines it), kept to those whose `Source:` equals the source given with `resume`, when one is given. One → that folder. None → say so and stop. Several → list each (source, approved or cancelled or pending, rows not terminal) and ask which in one AskUserQuestion call; without that tool, print the list and stop. The folder holding `.loop-state.md` is the run folder, whatever its `Run folder:` line says (rewrite that line once the run is approved).
2. **Approved test** (rule 2), before anything else: `Cancel` → print `Run <run folder> was cancelled at launch (Q2: Cancel); nothing to resume.` and stop, writing nothing.
3. **Reload the run's settings** from the `.loop-state.md` header: `Source:`, `Profile:`, `Switches:` (without `dry-run`) and `Notes:` govern the rest of the run; switches given with `resume`, apart from `retry=` and the `profile=` step 1 searched with, are ignored, and you say so. Run the profile check of launch step 1.1 on that profile; a gap stops here, writing nothing.
4. **Not approved** (a missing block, `pending`, `Revise`): run launch steps 2–5 again in this folder with the reloaded settings (a spec run reuses its `plan.md`), applying each revision of `<run folder>/revisions.md` again, in order, right after the adapter, as launch step 5's `Revise` does. Approved: go on.
5. **Conductor lock** ("Conductor lock"). Its answer decides step 6.
6. **Reconcile each row**:
   - `RUNNING`, its STATE.md `Dispatch:` equal to the row's and its `Status:` a worker token (`SHIPPED`, `CI-PENDING`, `MERGED`, `PARKED`, `ERROR`): the worker finished and its report was lost; handle STATE.md as its report ("Worker reports").
   - `RUNNING` otherwise, after `CONDUCTOR taken` or `taken-over`: the worker died with that session; retry it ("Dispatch"). The fresh worker continues from STATE.md and repeats no stage whose evidence is valid.
   - `RUNNING` otherwise, after `CONDUCTOR yours` (a `/clear` or compaction in this session): the worker may still run and notify. Start a watch (below) for the row's Worker and wait; `WORKER-STALE` retries it, `WORKER-DONE` handles STATE.md as its report.
   - `CI-PENDING`: start its CI poll again, or with `waits: outside merge` its merge wait (a duplicate result is stale and ignored).
   - `PARKED` whose STATE.md `## Question` reads `Kind: question`, `criterion` or `hard-stop` (its Stage carries `waits: answer`): an `Answer:` with its `Answered:` line and no worker since → it goes out with `Entry: answer` ("Dispatch"); an empty `Answer:` → ask ("Parked units"). A `Kind: report` park named by `retry=`, or whose `Answer:` begins with `retry` and has its `Answered: user` line, and a park of your own that `retry=` names: "Parked units", Retry. Every other `PARKED` row is terminal: nothing to ask; for a report, start its `answered` wait again.
   - Stale locks: as in "Locks".
7. With `after=` in `Switches:` and no unit dispatched yet: launch step 6.3 first.
8. Continue with "Loop".

Watch for a worker that may still run (`run_in_background: true`; the worker id and stamp from the row's Worker and Dispatch, worktree paths from the unit's STATE.md). It accepts a `Status:` only under the row's stamp. A missing STATE.md or an older stamp means the worker is starting, for 15 minutes from the dispatch time. It reports stale only after an hour with no change under the unit folder or its worktrees (a waiting worker refreshes STATE.md's `Updated:`), and has no deadline while activity continues.

```bash
"<scripts>/loop-wait.sh" worker <id> <worker id> <the row's Dispatch> <run folder>/<id> <worktree paths>
```

A watch result whose worker id is not the row's Worker, or whose row is no longer `RUNNING`, is stale: ignore it.

## Final report

Print, in this order:

1. **Blocked on you**: each `PARKED` unit with its question or reason, and for a `Kind: report` or a park of your own what has to be repaired, or which used-up limit the user would have to raise, and then `/sergios-tech:coder-loop resume <run folder> retry=<unit>`; each `ERROR` unit with its failure (the row's Last error); else "none". Below it, every `Not met:` line of the units' STATE.md files, with the unit: a criterion that was not met in full is for the user to accept. Say for each whether the user decided it, or nobody answered in time, and then what the repair achieved or why there was none. Name also each gap that was repaired because nobody answered.
2. **Units**: `| Unit | State | MR/PR | Rounds | Decisions | Note |`, one row per unit (decisions as a count with the STATE.md path; the note holds a `VERIFY SKIPPED`, `no CI ran` when the row's Stage carries it, a skip reason or the stack parent).
3. **Draft stacks**, landing order bottom-first, each marked `stack parent <id> <PARKED | ERROR>` when a parent ended so (the stack lands only after that unit is finished), or none.
4. **Follow-ups**: each unit's `## Follow-ups` list from its STATE.md, and your own (each unit whose Stage carries `instructions unchecked`, to rebase by hand if its base changed the rules); else none.
5. **Leftovers**, for the user to run: the worktrees and local branches the run created (worktrees: the `git -C <repo> worktree list` entries under `<run folder>/wt/`).
   - Per worktree, `git -C <repo> worktree remove <path>`. When `git -C <path> status --porcelain` lists files, which a plain remove refuses, print `git -C <repo> worktree remove --force <path>` with those files: the forced remove deletes them.
   - Then `git -C <repo> worktree prune` per lane clone, which also frees the branches of worktree folders deleted by hand (a deleted run folder leaves them locked).
   - Then `git -C <repo> branch -d <branch>` per `MERGED` unit; a branch still checked out in a main clone comes after Profile items' restore command.
6. **Profile items**: what the profile asks the final report to show (such as each main clone's restore command, or tickets to move to Done); else none.
7. **Run folder**: its path.
8. **Learn from this run**: always the last section, under a heading of its own, also when every unit was merged. One sentence: this command looks at what came back during the run and proposes checks that stop it next time. Then the command alone in a code block, with the real path, so that it can be copied: `/sergios-tech:coder-retro <run folder>`. A shorter summary of the run that you give later in this session ends with it too.

## Gotchas

- Each Bash block is its own shell: fill the placeholders in every block; a variable from an earlier block is empty.
- Worker and poll notifications arrive as new turns. Read `.loop-state.md` first, then act on the one that arrived.
- A worker's question reaches the user only through you: a PARKED report is never left unasked while you wait on other workers.
- The adapters and the schedule step only read. A `git fetch` is a write: it waits for the approval and runs in a worker's stage 0.
- A cancelled run is final: its folder stays as it is. Starting again is a new `/sergios-tech:coder-loop <source>`, which takes a new folder (launch step 1).
