# Source adapters

An adapter turns the source argument into `UNITS.md` in the run folder (format: `state-format.md`), one `## <id>: <title>` section per unit in source order. The launch step runs it first, before anything else. Each source section below holds what is specific to it; `## Every source` holds the rules all five share.

## Every source

- **Read-only.** An adapter only reads the source system: no checkbox ticked, issue edited, comment, label, transition or link created. Its only write is `UNITS.md` (and, for `spec`, `plan.md`) in the run folder.
- **Unit id.** One id per unit, unique in the run, made of letters, digits, `.`, `_` and `-` only: it becomes a folder name and an entry in comma-separated `Depends:` lists, and, as the source id (state-format.md `Split:`), the branch prefix `<source id>-<slug>`. Each section names its id format; a split unit's id is `<source id>.<repo>` (SKILL.md "Split"). A repeated id is a source error (see Failure).
- **Lane.** The repositories a unit changes, from the first of these that answers:
  1. The unit's own text: a `Repository:`/`Repo:` line, a path under a known repository, a repository the issue lives in, a Jira label or component the profile maps.
  2. The profile's `## Lanes` rules.
  3. The repository the run started in (its root directory name). A run started outside every git repository gets `Lane: unknown`, which the conductor reports as not ready (`lane unknown`).

  A profile whose `## Lanes` holds a **Lane derivation** rule has the last word: a unit that rule cannot place gets what the rule says (`Lane: unknown` unless it says otherwise), and rule 3 is never reached. Rule 3 applies only under a profile with no Lane derivation rule. Each source section below lists its lane sources in this order.

  Lane names are repository root directory names, each resolved to a local clone by the conductor's schedule step (the profile's `## Lanes`, the starting repository, its sibling directories). A unit that names several becomes one unit per lane before `UNITS.md` is written (SKILL.md "Split"), so each `Lane:` there names one. A lane with no local clone keeps its name in `Lane:` and makes the unit not ready with the reason `lane <name> has no local clone`; the unit is still listed. A lane the profile marks never a lane makes the unit not ready the same way, with the reason `lane <name> is never a lane`; the rest of the source runs.
- **Depends.** Ids of units in this run. A blocker outside the run is written `ext:<id>`; the source's own done reading (the unit's `Done-check:` form) says whether it is done. A dependency on an id that is neither a unit nor a resolvable `ext:` blocker is a source error. A cycle among in-run ids follows `## plan`.
- **Requirement.** The unit's text, copied verbatim with its acceptance criteria and `Tests` block, plus one pointer line `Source: <absolute path or URL>`. A copied line that starts with `## ` gets one more `#`, because the Requirement ends at the next `## ` heading. A copied line that starts with a header key of the unit (`Lane:`, `Split:`, `Depends:`, `Route:`, `Done-check:`, `Existing:`) is indented by two spaces, so each key matches `^<key>:` once per unit: the header line under the `## <id>` heading is the only one read. Text that belongs to the whole source (a plan's Global Constraints, a task list's Review Focus) stays in the source and is named in the pointer line: `Source: <path> (sections: Global Constraints, Review Focus apply)`.
- **Route.** `inline`, unless the section below says `plan`. The route is a hint the worker may raise from `inline` to `plan` by size; the conductor's `plan=<units>` switch forces `plan`.
- **Existing work.** Runs last, after the conductor's schedule step has resolved each unit's lane clones and base (both rules below need them); `UNITS.md` is written once every `Existing:` line is known. For each unit not already done by its Done-check, look for the unit's branch in its lane, read-only. `<pattern>` names the unit's branches: for a run-internal id (plan, spec and tasks units, whose ids start again at `1` or `A` in every list) only the exact branch the run would create, `<source id>-<slug>` (the profile's `## Bases` branch name); for an issue or ticket id, `<source id>-*`. A ref with a path segment before the id (`feature/1-bar`) is never the unit's.
  1. Local branches and the worktrees holding them: `git -C <repo dir> branch --list --format='%(refname:short) %(worktreepath)' '<pattern>'`. A branch with a worktree path gives `Existing: skip branch <branch> is checked out in <path>`, whatever the later steps find: stage 0 cannot check it out a second time, and the final report's Leftovers commands free it. The path may be another run's worktree, a deleted worktree git still registers, or the main clone itself; under a `main-clone` profile the main clone's own path is the unit's workspace and does not count.
  2. Remote branches, when the lane's `origin` is a GitHub repository or the profile supplies its forge's lookups: `git -C <repo dir> ls-remote --heads origin 'refs/heads/<pattern>'`. The `refs/heads/` prefix is what keeps out the refs with a path segment before the id, since a bare pattern also matches after a slash.
  3. For each remote branch, when the `origin` is a GitHub repository: `gh pr list --repo <owner/repo> --head <branch> --state open --json number,author`
  4. For a GitHub issue unit also an open PR whose body names `#<n>`: `gh pr list --repo <owner/repo> --state open --search "#<n>" --json number,author,body`, keeping the PRs whose body holds `#<n>` as a whole token.

  Own or someone else's follows the profile's `## Ship and merge` existing-work rule: own gives `Existing: adopt <branch> <PR>`, someone else's gives `Existing: skip <reason>` (name the author and the PR). An `origin` that is not GitHub gets its lookups from the profile, which supplies them for units from Jira; without them, and in a lane with no `origin`, only step 1 runs. Nothing found gives `Existing: none`. When the profile's existing-work rule finds the work already delivered (say an MR merged while the ticket still reads To Do), it gives `Existing: done <reason>`, which the conductor counts as done externally.
- **Branch with no open PR/MR.** Adopt it when every commit on it ahead of the base is authored by the local `git -C <repo dir> config user.email`; otherwise skip it with the reason. Read the authors without fetching (a fetch is a write, and nothing is written before the launch approval):
  1. `git -C <repo dir> log --format=%ae <base ref>..refs/remotes/origin/<branch>`, when that ref exists locally and its SHA equals the one `git ls-remote` printed.
  2. Else, for a GitHub `origin`: `gh api repos/<owner/repo>/compare/<base branch>...<branch> --jq '.commits[].commit.author.email'`. Other forges: the profile's lookup.
  3. Every email equals the local one: `Existing: adopt <branch> none`. Any other email: `Existing: skip branch <branch> has commits by <email>`. No commits ahead of the base, or authors that cannot be read: `Existing: skip branch <branch> exists without an open PR/MR; authors unread`.
  4. A local branch with no remote branch of its name (step 1 found it, step 2 did not), such as an earlier run's: the authors are `git -C <repo dir> log --format=%ae <base ref>..<branch>`. Every email the local one, or no commit ahead of the base (an empty branch, such as a failed checkout's, holds nothing to lose): `Existing: adopt <branch> none (local)`. Any other email: `Existing: skip branch <branch> has commits by <email>`.
- **Failure.** The source is unreadable or its access is missing (file absent, empty or without units; `gh` missing or not logged in; the repository or selector matches nothing; the Atlassian tools missing or refusing; a duplicate id; an unresolvable dependency): stop before the launch question. Print the exact error (the failed command with its stderr, or the tool's error text, verbatim), the source argument and the unit it concerns. Write no `UNITS.md`: an adapter writes it whole or not at all. Nothing is written outside the run folder.
- **Hand-back.** The adapter returns `UNITS.md` plus the units it cannot make ready (unit, reason), which the conductor puts on the launch sheet under `## Not ready`.

## plan

Source: a path to a plan file (the one `sergios-tech:coder-plan` writes, or any plan with a task level).

- **Units.** The plan's task level: the headings that name one piece of work each, such as `## Unit A: Add sub`, `### Task 3: Parser` or `## Phase 2: Storage`. A unit is an independently shippable task or phase, one that could merge on its own. Small sequential steps (a numbered list or checklist under the heading) stay inside their unit and are never units themselves. Plan text above the first unit (goal, architecture, Global Constraints, Review Focus) is context: named in each `Source:` pointer line, copied nowhere.
- **Id and title.** The label after the keyword as written (`A`, `3`, `2b`); a heading with no label gets `U<n>`, n being its position. The title is the heading text after the colon or dash.
- **Depends.** From the unit's `Depends:` line, or the plan's stated order and dependencies ("after B", "needs the schema from Task 2", a dependency table). `none` when the plan states none. Plan units that are not ordered by the plan are independent.
- **Open decisions.** An entry `D-<n>` of the plan's open decisions goes on the launch sheet with its recommendation and the units that wait for it. Each unit is written as if the recommendation were taken, so approving the sheet settles it that way, and `Revise` settles it otherwise.
- **Route.** `plan` when the unit lists four or more sequential steps (they run through `coder-run-tasks`); otherwise `inline`.
- **Done-check:** none. A plan is run-internal: nothing in it says a unit is done outside the run.
- **Cycles.** Detect cycles among in-run `Depends:` ids. Each unit in a cycle, and each unit that depends on one, is reported not ready with the reason `cycle <ids>` (the cycle's ids, in plan order); the units outside every cycle are listed and scheduled as usual, and `Depends:` keeps the plan's own text. A cycle is never a source error.
- **Lane.** `Repository:` or `Files:` lines in the unit, then the plan's header, then the profile, then the starting repository.

## spec

Source: a path to a spec or PRD (requirements, not tasks).

- **Plan first.** `sergios-tech:coder-plan` writes the plan into `<run folder>/plan.md` (SKILL.md, launch step 2). A `plan.md` already in the run folder is reused as is: a resume or a `Revise` does not plan again unless the user asks.
- **Open points.** Nothing is asked at this point. The plan lists its assumptions and its open decisions, and the launch settles the decisions (`## plan`, Open decisions).
- **Then apply `## plan`** to `<run folder>/plan.md`, for units, ids, `Depends:`, `Route:`, lane, cycles and `Existing:`. `Source:` pointer lines name both `plan.md` and the spec path.
- **Done-check:** none.
- **Launch sheet.** The unit split is the plan's: the sheet's source line names `plan.md`, so the user corrects the split there or through `Revise`.
- **Failure.** The spec unreadable or empty stops the run as in `## Every source`; a plan that yields no units stops it with the plan's path.

## tasks

Source: a path to a `TASKS.md`.

- **Units.** Each top-level item `- [ ] N. [size] Title` or `- [x] N. ...` (column 0). The item's indented lines belong to it; it ends at the next top-level item or heading. A nested checklist is part of the item, never a unit.
- **Id and title.** The item number `N` as written; the title is the text after `N.`, minus a leading bracketed size tag such as `[small]` or `[hard]`.
- **Depends.** A `Depends: 1, 2` line or an `after N` / `after N, M` line inside the item; `none` otherwise. An id naming no item of the file is a source error.
- **Done-check:** checkbox. A `[x]` item is done outside the run: it is listed (so its dependents resolve) and gets no worker. A `[ ]` item is open.
- **Requirement.** The whole item text: its `Files:`, `Interfaces`, `Skills:`, `Verify:` and `Done when:` lines. `Source:` names the task list and its Global Constraints and Review Focus sections when it has them.
- **Route.** `inline`.
- **Lane.** The item's `Files:` paths, then the file's header, then the profile, then the starting repository.
- **Cycles.** As `## plan`.

## gh

Source: `gh:<owner/repo> <selector>`, the selector being issue numbers (space or comma separated, `#` optional), `label:<x>` or `milestone:<y>`.

- **Read.**
  - Numbers: `gh issue view <n> --repo <owner/repo> --json number,title,body,state,labels,milestone,url`, in the order given.
  - Label: `gh issue list --repo <owner/repo> --label <x> --state open --limit 200 --json number,title,body,state,labels,milestone,url`, ascending by number.
  - Milestone: the same with `--milestone <y>` (a number or a title).
  - A result of exactly 200 issues stops the run: the selector is too broad to read whole.
  - A closed issue named by number is listed (Done-check satisfied); `label:` and `milestone:` list open issues only.
- **Id and title.** The issue number as the id (`42`), the issue title as the title. Cross-repository issues named in a body are never units.
- **Depends.** Blockers come from the issue body and the brief (and `gh issue view --comments` only when these name none): `blocked by #n`, `Blocked by: #n, #m`, `depends on #n`, case-insensitive. GitHub issue dependencies are read when the installed gh exposes them: probe with `gh issue view --help | grep -i -E 'block|depend'`; gh 2.46.0 lists no such `--json` field (its fields are assignees, author, body, closed, closedAt, comments, createdAt, id, labels, milestone, number, projectCards, projectItems, reactionGroups, state, title, updatedAt, url), so body text is the reading there. A blocker in the run is `<n>`; any other is `ext:<n>` (same repository) or `ext:<owner/repo>#<n>`. For each `ext:` blocker read `gh issue view <n> --repo <owner/repo> --json state`, `<owner/repo>` being the source's repository for `ext:<n>` and the named one for `ext:<owner/repo>#<n>` (`gh issue view` takes only a number or a URL); a blocker still open makes the unit not ready with the reason `ext:<n> not done`.
- **Done-check:** issue closed (`state` is `CLOSED`). A closed unit gets no worker; its dependents treat it as done.
- **Text used.** `"<scripts>/issue-read.sh" brief <owner/repo> <n>`, for each open issue, prints the newest brief that `/sergios-tech:coder-triage` or a maintainer has posted on it. Only a brief whose author has write access counts, because anyone can comment. Write down which text you used: `brief by <author>, <date>, <url>` or `the issue's own`, and with either of them each `ignored=` line. The launch sheet shows it. Except for blockers (Depends), no other comment is read.
- **Requirement.** The brief when there is one, else the issue body with its acceptance criteria and `Tests` block. Then `Source: <issue url>` and `Text used: <as above>`.
- **Lane.** A `Repository:` or `Repo:` line in the body, then the profile's rules, then the repository named `<repo>` (the second half of `<owner/repo>`) whose `origin` is that GitHub repository, then the starting repository.
- **Existing.** As `## Every source`, the pattern being `<n>-*`: local branches and their worktrees, remote branches, `gh pr list --head <branch>`, and an open PR whose body names `#<n>`.
- **Failure.** `gh` absent, `gh auth status` failing, a repository not found, an issue number not found, a brief that could not be read (`issue-read.sh` exits 1), or a selector that matches nothing: print the command's stderr verbatim and stop.

## jira

Source: `jira:<scope>`, the scope being a JQL query, a range `KEY-a..KEY-b`, an epic key, or a list of keys (comma or space separated). It is read through the Atlassian MCP tools only: pass the `cloudId` from the site the session offers, and request the fields the adapter needs (summary, description, status, assignee, issuetype, labels, components, issuelinks, and the project's acceptance-criteria field) plus every field the profile's rules name (such as `parent`). When such a rule needs another issue's fields (such as the parent's own `parent`), read that issue with `getJiraIssue` the same way.

- **Read.**
  - JQL: `searchJiraIssuesUsingJql` with the query as given, following every page.
  - Range: expand `KEY-a..KEY-b` to every key from number a to number b inclusive in one project (two project prefixes is a source error) and read each with `getJiraIssue`. A key in the range that does not exist or is not visible is skipped and returned to the conductor in a `Skipped keys:` line for the launch reply.
  - Key list: `getJiraIssue` per key; a missing key is a source error.
  - A single key: read the issue; when its type is Epic the units are its children (`searchJiraIssuesUsingJql` with `parent = <KEY>`), otherwise the issue is the one unit.
  - Order: the JQL result order, else ascending key number for a range, else the list as given.
- **Id and title.** The issue key as the id (such as `<KEY>-7`), the summary as the title.
- **Depends.** Each `issuelinks` entry of the unit that reads `is blocked by` (the entry carries `inwardIssue`) names a blocker. A blocker among the run's keys is that key; any other is `ext:<KEY>`. The adapter reads each `ext:` blocker's status: a blocker whose status is not `Done` makes the unit not ready with the reason `ext:<KEY> not done`, and the unit is still listed. Links that read `blocks` are the other side of the same link and add nothing.
- **Done-check:** status Done (the status named `Done`). A Done unit gets no worker; its dependents treat it as done.
- **Requirement.** The description, the acceptance criteria and the `Tests` block when the issue has them, plus `Source: <issue URL>`.
- **Lane.** Labels, components or description lines the profile maps to repositories, then the profile's other lane rules, then the starting repository (only under a profile with no Lane derivation rule; `## Every source`).
- **Existing.** The assignee check comes first, before any branch or MR lookup. Read the loop's own Jira user once with `atlassianUserInfo` (its `accountId`; a refusal is a source error, see Failure). A unit whose `status.statusCategory.key` is `indeterminate` (in progress or in review, whatever the project names those statuses) and whose `assignee.accountId` differs from it gets `Existing: skip assigned to <assignee display name> (<status name>)`, reported like any other skip; it gets no branch or MR lookup, so a remote branch for it changes nothing. A unit that is unassigned, or assigned to the loop's user, is worked as usual: the lookups below apply. The assignee and status come from the issue read above; the check calls no other Jira tool than `atlassianUserInfo`. Then look for the unit's branches in its lane as `## Every source` says, the pattern being `<KEY>-*` (local branches and their worktrees, then remote branches with `git -C <repo dir> ls-remote --heads origin 'refs/heads/<KEY>-*'`), and an open MR/PR for each remote one found by the profile's lookup (the profile names the forge and the command; the GitHub form in `## Every source` applies only to a GitHub `origin`). An MR/PR whose author is the token user's own gives `Existing: adopt <branch> <MR/PR>`; someone else's gives `Existing: skip <reason>` naming the author. A branch with no open MR/PR follows `## Every source`'s "Branch with no open PR/MR" rule (the profile supplies the author lookup for a non-GitHub forge).
- **Failure.** The Atlassian tools absent from the session, an authentication or permission error, a JQL syntax error, an unknown key in a list, or a scope that matches nothing: print the tool's error text verbatim and stop. The adapter calls no tool that creates, edits or transitions an issue.
