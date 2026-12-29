# State files

Every file a run keeps lives in the run folder (outside every git repository, never the session scratchpad). Re-invoking the skill resumes from these files alone: no state lives in a conversation.

```
<run folder>/
  .loop-state.md          conductor: header, launch answers, one row per unit
  UNITS.md                source adapter output
  revisions.md            each launch Revise applied, which a rebuild before approval applies again (below)
  plan.md                 spec source only: the plan the units come from
  spec-status.txt         spec source only: each repository the planner reads, its status --porcelain before planning
  launch-sheet.md         the sheet the user approved (template: launch-sheet.md)
  control.md              the user, optional: holds the run while it works (SKILL.md "Held and merged outside")
  <unit>/STATE.md         worker: progress, evidence, decisions, open question
  <unit>/fix-<n>/TASKS.md fix list <n>, with its .tasks-state.md; <n> counts the unit's fix lists, not review rounds: the next is the highest existing fix-* plus 1, a folder that does not exist yet (worker-brief "Fix path"); a task that failed leaves `task-<k>-<repo>.patch` there
  <unit>/debug-<n>.md     the report of coder-debug on failure <n> (worker-brief "Cause first")
  <unit>/review-<n>.md    the review report of round <n>
  <unit>/review-rebase-<n>.md  the report of the conflict round after base-sync rebase <n> (worker-brief "Review bar and rounds"), outside the five
  <unit>/review-sync-<k>.md  the report of the conflict round after pre-verify sync <k> (worker-brief "Base sync"), outside the five
  <unit>/pr-body.md       the PR/MR description the worker maintains
  <unit>/plan/            plan route: the unit's plan and TASKS.md, with its .tasks-state.md
  <unit>/plan-<k>/        plan route: tasks added after plan/TASKS.md exists, from plan-2/ (worker-brief "Stages", 1 Implement)
  locks/                  profile locks, one directory per lock name; locks/conductor/ is the conductor lock
  wt/<unit>-<repo>/       worktrees (worktree mode only), and in either mode any worktree a profile's stage names
  wt/<unit>-base/         a red gate's throwaway base worktree, removed after the check (either mode)
```

One writer per file: the conductor writes `.loop-state.md`, `UNITS.md`, `launch-sheet.md`, `<run folder>/revisions.md`, `plan.md` (through its planning subagent), `spec-status.txt` and `locks/conductor/`; a worker writes its own `<unit>/` folder, its worktrees and the profile locks it holds. A worker's report and its STATE.md are the conductor's inputs for a row; the conductor never edits a STATE.md except to write the `Answer:` and `Answered:` lines of a `## Question` block. A session that runs `answer` writes the same two.

## `.loop-state.md`

````markdown
# Loop state

Source: <path | gh:<owner/repo> <selector> | jira:<scope>>
Profile: <absolute path>
Switches: <recommendations, ship=…, merge=…, plan=…, parallel=…, dry-run, after=<run folder> — as given, as a Revise changed them, then as resolved on Approve>
Notes: <free-text notes verbatim, or none>
Run folder: <absolute path>
Approved at: <ISO-8601 timestamp, or pending>

Launch answers:

```text
At: <ISO-8601 time of this launch round's answers>
Q1: <the answer verbatim, or `fixed: <switch or profile section>`>
Q2: <Approve | Revise: <text> | Cancel>
```

| Unit | Lane | Blockers | Base | Stage | Status | Branch | MR/PR | Round | Worker | Dispatch | Entry | Retries | Last error | Updated |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| <id> | <repo> | <ids not yet done, or none> | <ref> | <n Name> | <status> | <branch> | <link> | <0-5> | <agent id> | <ISO-8601> | <entry> | ERROR <n>/2, poll timeout <n>/2, base-moved <n>/1 | <reason, or none> | <ISO-8601> |

## Approved writes

<pending, until Q2: Approve; then this line and every launch-sheet `## Writes` group that applies:>
Approved at <ISO-8601>; ship=<level>; merge set: <unit ids, or none>
<group heading as on the sheet, such as "Levels pr and merge">:
- <exact command form, verbatim from the sheet>

## Decisions
| # | Question | Options | Chosen | Why |
|---|---|---|---|---|
| 1 | <a conductor question or decision> | <every option> | <the option taken> | <recommended | user answer, and the reason> |
````

- **Approved** means `Approved at:` holds a timestamp and the last `Q2:` line is exactly `Q2: Approve`. Anything else (`pending`, `Revise`, `Cancel`, an empty or missing block) is not approved: write nothing outside the run folder; on `Cancel` report the cancelled run and stop; otherwise ask again. Every launch round appends an `At:` line and its `Q1:`/`Q2:` pair, whatever the answer (Approve, Revise or Cancel); the last pair decides.
- On `Approve`, rewrite `Switches:` with the resolved `ship=` and `merge=` values, `merge=` holding the merge set SKILL.md launch step 5 recomputes (its unit ids, or `none`); later steps read the ship level and the merge set there.
- **`## Approved writes`** (after the unit table) holds `pending` until the launch is approved. On `Approve` the conductor replaces it with the `Approved at` line and copies every launch-sheet `## Writes` group marked "applies", heading and forms verbatim; a group that does not apply is left out. It is the launch approval's record of the run's writes: a skill that asks whether a write is approved reads it here, and each dispatch brief quotes the groups that apply to its unit. A form not in it is not approved.
- **Status** values: `PENDING` (blocked), `READY`, `RUNNING`, `CI-PENDING`, then the terminal `SHIPPED`, `MERGED`, `PARKED`, `ERROR`, `SKIPPED` (terminal only while the row's Stage carries no `waits:`). A worker returns only `SHIPPED`, `CI-PENDING`, `MERGED`, `PARKED` or `ERROR`; `PENDING`, `READY`, `RUNNING` and `SKIPPED` belong to the conductor.
- **Blockers** lists dependency ids not yet done; write `no checkable requirement`, `blockers <ids> run side by side: needs ship=local or ship=merge`, `cycle <ids>`, `ext:<id> not done`, `lane <name> has no local clone`, `lane <name> is never a lane`, `lane unknown` or a reason the profile's `## Bases` names (`several integration branches: <names>`) for a unit that cannot become ready in this run; `stack parent <id> lacks <ids>` for a unit waiting on its parent's rebase, and `stack parent <id> <PARKED | ERROR>` on a started stacked unit (SKILL.md "Ready set").
- **`## Decisions`** (the last section) logs the conductor's own questions and decisions, with STATE.md's columns: each recommended answer taken under `recommendations`, each answer the user gave to a conductor question.
- **Stage** is `<n> <Name>` from the profile's stage table, plus `waits: <entry>` while a re-dispatch waits for a slot or a lane, plus `no CI ran` once a CI poll read green as `skipped` or `no-checks` (SKILL.md "CI-PENDING poll"), kept through later rewrites until a poll reads checks; the final report's Note shows it. Likewise `instructions unchecked` once a green read's instruction check could not read the base's changes (SKILL.md "CI-PENDING poll"); the final report lists that unit under Follow-ups. A `question` or `hard-stop` park carries `waits: answer` from the park until its `Entry: answer` dispatch, so it also waits for the user's answer; a `report` carries it from its release (SKILL.md "Parked units"). A row whose PR/MR somebody else merges carries `waits: outside merge`. **Round** is the review round (0 before review); a conflict round (worker-brief "Review bar and rounds") leaves it unchanged.
- **Worker**, **Dispatch** and **Entry** describe the unit's latest dispatch: the agent id, the `Dispatch:` stamp its brief carried, and its entry (`start`, `resume`, `answer`, `rebase <reason>`, `ci-green`, `ci-red` or `merged-outside`; a `ci-` entry's result line is not kept, a retry reads the pipeline again). All three hold `-` before the first dispatch.
- **Retries** holds the unit's three counts, read from here and never from memory: `ERROR <n>/2`, the worker ERRORs of the unit (evidence mismatches included); `poll timeout <n>/2`, its consecutive CI polls that ended in `timeout` or `error` (any other poll result sets it back to 0); and `base-moved <n>/1`, the `Entry: rebase base-moved` dispatch the unit got as a stack parent (SKILL.md "Ready set"). They start at `0/2`, `0/2` and `0/1`. **Last error** is the reason of the latest ERROR (the report's `Reason:`, STATE.md's `Error:`, or `evidence mismatch: <what>`), else `none`.
- Rewrite a unit's row after every dispatch, worker report and poll result; set `Updated`.

## `UNITS.md`

One section per unit, in source order (the units of a split together, in split order). The adapter writes it once; the conductor adds nothing but corrections the user asked for at launch, each one recorded in `<run folder>/revisions.md`. The header lines right under the `## <id>` heading are authoritative: `Depends:` there is the only dependency reading, and text inside `Requirement:` is source context, never parsed for dependencies (the adapter indents any copied header-key line, so `^Depends:` matches once per unit).

```markdown
## <id>: <title>
Lane: <repo name, or unknown>   (one per unit: the launch splits a unit that names several, SKILL.md "Split")
Split: <none | <source id> into <unit ids in split order>>
Depends: <none | id[, id…]>   (an id outside this run is written ext:<id>)
Route: <inline | plan>
Done-check: <how the source says this unit is done outside the run: checkbox | issue closed | status Done | none>
Existing: <none | adopt <branch> <MR/PR | none | none (local)> | skip <reason> | done <reason>>   (adopt … none: a remote branch with no open MR/PR; none (local): a local branch the remote lacks, sources.md "Branch with no open PR/MR"; done: the profile's existing-work rule found the work already delivered, which counts as done externally)
Requirement: <the requirement text, or a pointer to it; acceptance criteria and the Tests block belong here, and last the line `Acceptance (assumed): <results>` when the launch proposed them. Continues until the next `## ` heading.>
```

- **Split** names the source item a split unit came from and every unit of that split, in split order: `Split: 42 into 42.backend, 42.frontend`. The **source id** is that item's id; a unit with `Split: none` is its own source item, so its source id is its id. Branch names, commit subjects, PR/MR titles and the done transition use the source id.

## `revisions.md`

`<run folder>/revisions.md` holds every launch `Revise` the conductor applied, one section each, appended in order (SKILL.md launch step 5). It exists only after the first one. The adapter rewrites `UNITS.md` whole, so a rebuild before approval (SKILL.md "Resume" step 4) applies every section again, in order, right after the adapter: this file, not the conversation, is what keeps a revision across a `/clear`.

```markdown
## Revision <n>
At: <the At: time of the launch round whose Q2 asked for it>
Asked: <the user's change verbatim, from Other or from the follow-up message>
- <UNITS.md | Switches: | Notes:>: <one edit, worded so that it applies again to a fresh adapter output: "split C into C1 (parser) and C2 (CLI); C2 Depends: C1", "parallel=1">
```

## `<unit>/STATE.md`

```markdown
# <unit id>: <title>

Stage: <n Name>
Head: <sha of the branch tip>
Round: <0-5>
Status: <RUNNING | SHIPPED | CI-PENDING | MERGED | PARKED | ERROR>
Dispatch: <the Dispatch: stamp of the brief of the worker that wrote this file last>
Updated: <ISO-8601 time of the worker's last write or wait check>
Error: <only with Status: ERROR: the reason, as in the report's Reason: line>
Branch: <branch>
Base: <ref; a stacked unit: origin/<parent branch> at <sha>; a merged start: merge of <branch>, <branch> at <sha>>
Worktree: <absolute path, or main clone>

## Evidence
- <n Name> | <PASS | FAIL | SKIPPED> | <the step's own result line, SHA or URL, verbatim> | Head <sha7> | <ISO-8601>

## Decisions
| # | Question | Options | Chosen | Why |
|---|---|---|---|---|
| 1 | <question> | <every option offered> | <the option taken> | <launch answer | profile gate answer | recommended | user answer | worker choice, and the reason> |

## Known minor findings
- <finding below the blocking bar, with its location>

## Follow-ups
- <work outside the unit's scope that would help, one line each>

## Question
Kind: <question | criterion | hard-stop | report>
Text: <the question, or the reason the unit stopped>
Options: <the options, when it is a question>
Recommendation: <the recommended option and why>
Default: <only for a criterion: what happens without an answer, `repair it` or `go on and merge with the remark`>
Answer: <empty until the conductor writes the user's answer; for a report: `retry <time>: <what was repaired>`>
Answered: <user | recommendation | no answer in time, and the ISO-8601 time; written together with the answer, absent while it is empty>
```

- **Dispatch**: every worker writes its brief's stamp here first, before any other step (worker-brief "Start or resume"). The conductor accepts a `Status:` only while this equals the row's Dispatch, so a status the previous worker left is never read as the current worker's result.
- **Updated**: rewritten with every STATE.md write and on every check of a wait (worker-brief Gotcha 8), so the conductor's watch (SKILL.md "Resume") sees a worker that waits on a lock or a child.
- **Error**: present only while `Status: ERROR`; a worker that sets `Status: RUNNING` deletes it.
- **Evidence**: append one line per stage run, before the next stage starts; the line is the step's own output (its PASS line, the commit SHA, the PR URL), never a paraphrase. The one exception is a carry-over line ("Evidence validity"). A stage that runs again adds a line; older lines stay.
- **Resume**: the start stage follows the entry (worker-brief "Start or resume" step 5). A worker whose STATE.md has no `Head` yet starts at the stage `Stage:` names.
- **Decisions**: one row per question or decision met, including launch-answer hits and, with `recommendations` on, every recommended answer. `Options` lists the rejected options too. Rows are copied into the MR/PR description.
- **Known minor findings**: present once a review round lists any; copied into the PR description.
- **Follow-ups**: present once the worker finds work outside the unit's scope; the conductor's final report collects every unit's list.
- **Question**: present only while `Status: PARKED`. `question` and `hard-stop` are put to the user by the conductor; so is `criterion`, a criterion met only in part in a unit the run would merge, which goes on with its `Default:` after the criterion wait (SKILL.md "Parked units") without an answer; `report` carries a reason only (review not converged, unit unfinishable) and is listed in the final report. A resumed worker moves the answered block into `## Decisions` and deletes it.

### Evidence validity

The one rule for which evidence still counts. A worker uses it to choose its start stage (worker-brief "Start or resume"); the conductor uses it to accept a token (SKILL.md "Worker reports"). A stage is judged by its last line alone (stage 6 by its last push or merge line, below): an earlier line of the same stage (a review round that changed code, a gate that failed before its fix) neither counts nor blocks.

- **Passed**: the last line is `PASS`. Stage 4 also passes on `SKIPPED` (`VERIFY SKIPPED`), and a stage that does not apply records `SKIPPED`, which passes (Full checks whose gate commands all ran at stage 2 on the same Head, stage 7 with no done transition).
- **Ancestor rule, stages 0 and 1**: a 0 Prepare or 1 Implement line stays valid while the Head it names is an ancestor of the current Head (`git -C <worktree> merge-base --is-ancestor <sha> HEAD`).
- **Current-Head rule, from stage 2 on**: a line counts only when it names the current Head. A stage whose last line names an older Head has not passed.
- **Stage 6, push and merge lines**: stage 6 is judged by its last push or merge line; its base sync, `checks canceled by the base`, `ci-retry`, `ci-red`, `marked ready` and `queued` lines record steps inside the stage and never pass it. A merge line is a stage 6 `PASS` line whose result opens with `merged`; any other stage 6 `PASS` line is a push line, which every push writes for its Head (`6 Ship | PASS | pushed <PR/MR URL> | Head <sha7> | <time>`). A push line passes stage 6, except for a merge-set unit (`merge this unit: yes`): there it means pushed and waiting for CI, and only a merge line passes the stage. At level `local` nothing is pushed and stage 6 needs no line.
- **Full-checks stand-in**: the full checks include the quick check, so a stage 5 Full checks `PASS` on the current Head also stands in for stage 2. Stage 2 never stands in for stage 5. A line named `4 Re-gate` or `5 Verify` comes from a run started before the two stages changed places: read it by its name, as Full checks or Verify.
- **Carry-over lines**: when a base sync or a pre-verify sync (worker-brief "Base sync") or the profile's ship or merge step rewrites the head (a rebase, a squash, a forge-side rebase), the worker appends carry-over lines for the new Head. Each names the new Head, keeps that stage's earlier `PASS` or `SKIPPED` (never raised to `PASS`) and holds the proof worker-brief or the profile names; it then counts as that stage's last line. A carry-over line without its proof counts for nothing. A rewrite that needed a conflict resolution, whose post-rebase check is red, or onto a base that changed the repository's instruction files (worker-brief "Base sync" step 3), carries stages 0 and 1 only, so stage 2 and every later stage run again.
