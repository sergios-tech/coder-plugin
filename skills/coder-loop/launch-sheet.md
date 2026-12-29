# Launch sheet

The launch step writes `<run folder>/launch-sheet.md` from the template below, prints it in full in the reply, then asks the two questions below in one AskUserQuestion call. The approval covers the writes the sheet lists and nothing else, so the sheet is complete before the question: fill every placeholder from `UNITS.md`, the profile and the arguments; leave none.

## Template

````markdown
# Launch sheet: <run name>

Source: <source as given>
Profile: <absolute path>
Run folder: <absolute path>
Switches: <as given>
Notes: <free-text notes verbatim, or none>

## Units

| Unit | Title | Lane | Base | Route | Ship | Stack parent | Existing |
|---|---|---|---|---|---|---|---|
| <id> | <title> | <repo> | <ref> | <inline or plan> | <local, pr, merge, "asked", or pr (Draft forced: <reason>)> | <unit id, several joined with " + " for a merged start, or none> | <the unit's Existing: value: none, adopt <branch> <MR/PR, none or none (local)>, skip <reason> or done <reason>> |

Text used: <GitHub issues only: each unit's `Text used:` with the briefs that were ignored and why (sources.md `## gh`), or none>

Splits: <one line per source item split by repository, `<source id> into <unit ids in split order>` (each unit depends on the one before it), or none>

## Not ready

Skipped keys: <the adapter's `Skipped keys:` list (range keys that do not exist or are not visible), or none>

<One line per unit that cannot start in this run: id, reason (no checkable requirement, cycle <ids>, ext:<id> not done, lane <name> has no local clone, lane <name> is never a lane, lane unknown, several integration branches: <names>, blockers <ids> run side by side: needs ship=local or ship=merge, blocker in another lane that will not merge and that the profile gives no start on), or "none".>

## Order and serialization

- Ready at start: <ids>. Dispatch order: <ids>. Concurrent workers: <parallel>.
- Same-lane rule: <the profile's: what runs together, what waits>.
- Starts after: <the run folder of `after=`, with its units that are still open, or none>.
- Same files: <one line per overlap: the units, or the unit and the open PR/MR with its author, and the file; or none>. Branches that nobody has pushed can't be seen.
- Merges: <serialized per target branch, lock names; "by the forge's merge queue" when the profile says so>.
- Locks: <profile locks, each with the stages, steps or runs that hold it and its wait limit, or none>.
- Profile items: <what the profile asks this section to show (such as each lane's main clone with its checked-out branch and its uncommitted files), or none>.

## Policy

- recommendations: <on | off>. <On: every question and decision takes the recommended answer, logged; only hard stops and the next line stop. Off: a question the launch answers do not cover parks and is put to you.>
- Criteria met only in part: <level merge: "a unit of the merge set stops before its push and asks you. Without an answer after <the criterion wait, from SKILL.md "Parked units"> it repairs the gap, once, and goes through review and all checks again; what is still not met then is merged with the remark `Not met`. The other units don't wait"; else "the PR says `Not met`; nothing is merged by this run">.
- Plan route: <units>. Parallel: <n>. Dry run: <yes | no>.
- Assumed criteria: <each unit whose text named no checkable result, with the results proposed for it, or none>. Approving the sheet makes them that unit's requirement. To change them, answer Revise with `<id>: <what must be true when it is done>`.
- Open decisions of the plan: <each `D-<n>` with its question, its recommendation and the units that wait for it, or none>. Approving the sheet takes each recommendation. To decide otherwise, answer Revise with `D-<n>: <answer>`.
- Steps that can't be undone: <each unit whose requirement asks to change a database schema, to migrate or delete data, or to remove files or features, with that step in its own words, or none>. Approving the sheet approves exactly these steps.
- Permissions: the workers run in the background, where nobody answers a permission prompt. The session must allow, without asking: the writes below, the project's own commands, the plugin's skills and its scripts in `<scripts>`, and the commands that only read (`git -C <path> status`, `diff`, `log`, `rev-parse`, `merge-base`, and the profile's reads of PRs/MRs and pipelines).
- Extra reviewers: when a tool that `coder-review` takes as an extra reviewer is installed and signed in, each review round also gives the code to its service, at every ship level. To prevent it, answer Cancel and start again with `CODER_REVIEW_EXTRA=off` in the session's environment, or with a profile whose review step has `--no-extra`.

## Stages

<The profile's stage table as numbered lines: stage, what runs, pass condition. Then the repository-level gate commands detected at the base ref, per lane, or "none detected"; a worker adds per-package gates for the files its unit changes at stage 5. Then, per lane, the CI steps those gates do not cover, each marked `CI only` (or "CI only: none"), with the line: "Not run locally; answer Revise with `gate <lane>: <command>` to make one a gate.">

## Writes

<The profile's Pre-approvable writes, as exact command forms, grouped: every level / pr and merge / merge only. Mark each group "applies" or "does not apply" once the ship level is answered; before that list all.>

Merge method per lane: <method>. Done transition: <the profile's, per source, or none>.

## Hard stops

<The profile's hard stops, verbatim. These park the unit whatever the answers.>
````

## The question call

One AskUserQuestion call, questions in this order. Omit question 1 when a switch or the profile fixes the ship level, or when the profile allows only one level for every unit's lane (say `local` because no lane has an `origin`), and record `Q1: fixed: <switch or profile section, with the reason>` instead.

1. Ship level.
   - header: `Ship level`; multiSelect: false
   - question: `How far should each unit ship? Sheet: <absolute path of launch-sheet.md>`
   - options, labels exactly:
     - `local`: the branch stays local; nothing is pushed.
     - `pr`: push the branch and open a Draft PR/MR; stop there.
     - `merge`: as `pr`, then merge on green for every unit not stacked, not on `skip` and not kept Draft by the profile (the sheet's Ship column names those), within the `merge=` units when that switch is given. To limit it, answer through Other with `merge <id>[, <id>...]`: the listed units merge, the rest ship at `pr`.
2. Approval.
   - header: `Launch`; multiSelect: false
   - question: `Approve the launch sheet at <absolute path of launch-sheet.md>?`
   - options, labels exactly:
     - `Approve`: the sheet's writes are approved; the run starts.
     - `Revise`: name the change through Other; the sheet is rebuilt and asked again.
     - `Cancel`: stop; nothing is written outside the run folder.

After the answers:

- Append an `At: <current ISO-8601 time>` line and both answers verbatim to the `Launch answers:` block of `.loop-state.md`, for every answer (Approve, Revise or Cancel); a call that returns no answer appends nothing (SKILL.md launch step 5). On `Approve`, the Approve bullet of SKILL.md launch step 5 recomputes the merge set and the stack parents, rewrites the sheet's Ship and Stack parent columns, and sets `Approved at:`, `Switches:` and the `## Approved writes` block.
- `Revise` picked with no Other text: reply asking what to change and wait. Apply the change as the Revise bullet of SKILL.md launch step 5 says (it records the change in `<run folder>/revisions.md` and re-runs launch steps 3–4), then ask again; each round appends its pair.
- `Cancel`: record it, report the run as cancelled, stop.
