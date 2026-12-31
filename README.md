# coder-plugin

Skills for working on code from the first idea to a reviewed, tested pull request, in any language. Each one does a single job and says at the end how it went. `coder-loop` chains them and works through a whole batch of tasks while you are away.

They need only `git` and what a coding session brings along: no other plugin and no account anywhere.

## Install

In a session, type:

```
/plugin install sergios-tech --marketplace sergios-tech/plugins
```

If your version doesn't know `--marketplace` yet, do it in two steps:

```
/plugin marketplace add sergios-tech/plugins
/plugin install sergios-tech@sergios-tech
```

**Do you get this error?** `Cannot add marketplace "sergios-tech": its source doesn't match its extraKnownMarketplaces entry in user or managed settings`

You already have this marketplace from its older address, `sergios-tech/code-display`, usually because of Code Display. Both addresses use the name `sergios-tech`, and only one address per name is accepted. Close the dialog with Esc and install without `--marketplace`:

```
/plugin marketplace update sergios-tech
/plugin install sergios-tech@sergios-tech
/reload-plugins
```

You can keep the older address: both offer the same plugins in the same versions. [More on this](docs/setup.md#cannot-add-marketplace-sergios-tech).

When you type `/coder-`, the 18 skills are listed. If they aren't, type `/reload-plugins` or start a new session.

- **Update:** type `/plugin`, open the plugin on the tab "Installed", and choose "Update now".
- **Remove:** the same place, "Uninstall". What the skills wrote stays in `~/.local/state/sergios-tech/` until you delete it.

You need git and bash 3.2 or newer, on Linux, macOS or WSL. Native Windows, such as PowerShell, is not supported: the skills stop there with a message, so start your session in WSL. For GitHub issues and pull requests you also need [`gh`](https://cli.github.com/), signed in.

## Quick start

**Review what you have just changed.** Every finding is checked by someone who did not raise it; `--fix` repairs the proven ones:

```
/sergios-tech:coder-review --fix
```

**Prove that it works.** The skill runs the product as a user would, instead of running its tests again:

```
/sergios-tech:coder-verify the export also works for an empty list
```

**Hand over a batch.** Write down what you want, cut it into units, and let the loop work through them. It shows a launch sheet first and does nothing before you approve it:

```
/sergios-tech:coder-spec let members export their loans as CSV
/sergios-tech:coder-plan <the SPEC.md it wrote>
/sergios-tech:coder-loop <the PLAN.md it wrote> ship=pr
```

`ship=local` stays on local branches, `ship=pr` opens draft pull requests, and `ship=merge` merges what is green. Add `dry-run` to see only the launch sheet.

## An example: from one prompt to the loop

A library's web page shows members their loans, and they should be able to download them. This is the whole way, with every skill in its place:

![A prompt becomes a specification, is completed by a prototype, cut into a plan and worked through by the loop, which builds, reviews, verifies and ships each unit. The remaining skills each do one job on their own.](docs/diagrams/skills-from-prompt-to-loop.svg)

**1. Say what you want.** `coder-spec` reads the project first, so it asks you only what the code and the documents can't answer. It writes a `SPEC.md` with numbered criteria (`AC-1`, `AC-2` and so on), each one something that can be checked: "no loans: only the header row" instead of "handles empty lists". Read them carefully, because everything after this is measured by them.

```
/sergios-tech:coder-spec let members export their loans as CSV
```

**2. Settle what is still open.** Most of the time you can leave this step out. It helps when trying something is faster than discussing it. `coder-prototype` builds the least that can answer one question. You try it and decide, the decision goes into the specification with its reason, and the code is not used again.

```
/sergios-tech:coder-prototype "one file per year?" --spec <the SPEC.md>
```

**3. Cut it into units.** A unit is a piece that can be built, reviewed and merged alone. `coder-plan` writes down which files each unit touches, what it waits for and how to prove that it works. A table shows which unit meets which criterion, so none gets lost. Here, B needs A, because the button calls the export.

```
/sergios-tech:coder-plan <the SPEC.md>
```

**4. Hand it over.** `coder-loop` finds the project's checks and shows a launch sheet: the units, their order, and every kind of command that writes something. Nothing starts before you approve it, and what is not on it is not done.

```
/sergios-tech:coder-loop <the PLAN.md> ship=pr
```

**Inside the loop,** each unit gets a worker of its own, which calls the other skills by itself:

| Stage | Skill | What happens |
|---|---|---|
| Build | `coder-tests` | One behaviour after the other: a test that fails, then the code that makes it pass. A large unit is cut up by `coder-tasks` and built by `coder-run-tasks`, one commit for each task. |
| Quick check | | Types, lint and the tests that the change affects. |
| Review | `coder-review` | Several searchers look at the change from different sides. Someone else tries to disprove each finding. In the first round, the proven ones are repaired at once. |
| Verify | `coder-verify` | Starts the product and downloads the file as a member would, also with no loans at all. |
| Ship | | All checks of the project once, then a draft pull request. |

**When something is wrong,** the unit goes round again. If the product doesn't work or a check turns red, `coder-debug` first proves the cause. `coder-tasks` makes a list of the repairs, also for what a later review round finds, and `coder-run-tasks` works through it. Then come the quick check and a new review, so no repair gets past the review. After five review rounds the unit stops and waits for you, instead of going on for ever.

**5. Read the report.** It begins with what is blocked on you. Here you find two draft pull requests: B builds on A, so merge A first. `coder-retro` can then look at what came back during the run and propose checks that prevent it next time.

**The other seven** each do one job, whether you use the loop or not. `coder-triage` and `coder-tickets` are other ways in: issues that people filed, or a ticket that you write, can go to the loop without a specification. `coder-architecture` and `coder-deep-review` look at code that is there already. `coder-simplify`, `coder-ship-check` and `coder-commit` are for changes that you make by hand.

More about it: [how the loop works](docs/how-the-loop-works.md) and [the cycles](docs/cycles.md).

**The same picture as text,** for a terminal or an editor:

```text
┌────────────────────────────────────────────────┐    ┌────────────────────────────────────┐
│ 1  coder-spec: say what you want               │    │ SPEC.md                            │
│    /sergios-tech:coder-spec let members        │───►│ AC-1 one row for each of my loans  │
│        export their loans as CSV               │    │ AC-2 no loans: only the header row │
│    Asks only what the project cannot answer.   │    │ AC-3 never another member's loans  │
└────────────────────────────────────────────────┘    └─────────────────┬──────────────────┘
                        ┌───────────────────────────────────────────────┘
                        ▼
┌────────────────────────────────────────────────┐    ┌────────────────────────────────────┐
│ 2  coder-prototype: only if a question is open │    │ SPEC.md, with your answer          │
│    /sergios-tech:coder-prototype               │───►│ Decision: no, one file for all     │
│        "one file per year?" --spec SPEC.md     │    │ years, because people sort it      │
│    The answer stays, the code is not reused.   │    │ themselves                         │
└────────────────────────────────────────────────┘    └─────────────────┬──────────────────┘
                        ┌───────────────────────────────────────────────┘
                        ▼
┌────────────────────────────────────────────────┐    ┌────────────────────────────────────┐
│ 3  coder-plan: cut it into units               │    │ PLAN.md                            │
│    /sergios-tech:coder-plan SPEC.md            │───►│ A  loans as CSV: AC-1, AC-2, AC-3  │
│    Each unit can be built, reviewed and        │    │ B  the button on the page: AC-1    │
│    merged alone.                               │    │    B needs A                       │
└────────────────────────────────────────────────┘    └─────────────────┬──────────────────┘
                        ┌───────────────────────────────────────────────┘
                        ▼
┌────────────────────────────────────────────────┐    ┌────────────────────────────────────┐
│ 4  coder-loop: hand it over                    │    │ Launch sheet                       │
│    /sergios-tech:coder-loop PLAN.md ship=pr    │───►│ 2 units, first A, then B           │
│    Finds the checks of your project.           │    │ every command that writes          │
│    Nothing starts before you approve.          │    │ You: Approve                       │
└────────────────────────────────────────────────┘    └─────────────────┬──────────────────┘
                                                                        ▼
┌─ INSIDE THE LOOP: a fresh worker for each unit ──────────────────────────────────────────┐
│                                                                                          │
│ ┌─────────────┐  ┌─────────────────┐  ┌──────────────┐  ┌──────────────┐  ┌────────────┐ │
│ │ coder-tests │─►│ Quick check     │─►│ coder-review │─►│ coder-verify │─►│ Ship       │ │
│ │ for each    │  │ types, lint and │  │ searchers    │  │ runs the     │  │ all checks │ │
│ │ behaviour:  │  │ affected tests  │  │ find, others │  │ product as   │  │ once, then │ │
│ │ first test, │  │                 │  │ check; up to │  │ a member     │  │ draft pull │ │
│ │ then code   │  │                 │  │ 5 rounds     │  │ would        │  │ request    │ │
│ └─────────────┘  └─────────────────┘  └──────┬───────┘  └──────┬───────┘  └────────────┘ │
│                           ▲                  │                 │                         │
│                      check again         findings        doesn't work                    │
│                           │                  │                 │                         │
│                           │                  ▼                 ▼                         │
│ ┌─────────────┐  ┌────────┴────────┐  ┌──────────────┐  ┌──────────────┐                 │
│ │ Large unit  │  │ coder-run-tasks │  │ coder-tasks  │  │ coder-debug  │ No repair gets  │
│ │ coder-tasks │  │ repairs, with   │◄─│ a list of    │◄─│ proves the   │ past the review:│
│ │ and coder-  │  │ one commit for  │  │ what has to  │  │ cause before │ the unit goes   │
│ │ run-tasks   │  │ each            │  │ be repaired  │  │ a repair     │ round again.    │
│ └─────────────┘  └─────────────────┘  └──────────────┘  └──────────────┘                 │
└───────────────────────┬──────────────────────────────────────────────────────────────────┘
                        ▼
┌────────────────────────────────────────────────┐    ┌────────────────────────────────────┐
│ 5  Two draft pull requests and a report        │    │ coder-retro                        │
│    A, and B on top of it: merge A first.       │───►│ what came back in this run, and    │
│    First in the report: what is blocked on you │    │ which check would prevent it       │
└────────────────────────────────────────────────┘    └────────────────────────────────────┘

THE OTHER SEVEN, each for one job, with or without the loop

  coder-triage         sorts filed issues; ready ones can go to the loop
  coder-tickets        writes one good story, task or bug for your tracker
  coder-architecture   finds what makes every change harder
  coder-deep-review    audits a folder or a project, old code too
  coder-simplify       makes changed code simpler, behaviour stays the same
  coder-ship-check     coder-simplify, then coder-verify, in one go
  coder-commit         one clean commit on top of the current base
```

## Documentation

| Page | Answers |
|---|---|
| [Setup](docs/setup.md) | How do I install it, prepare my project, give permissions and do a first run? What if something doesn't work? |
| [How to use it](docs/usage.md) | Which skills do I need for what, and how do I hand over a batch? |
| [How the loop works](docs/how-the-loop-works.md) | What happens between my approval and the merge? With diagrams, from the whole picture to the single file. |
| [The cycles](docs/cycles.md) | How do build, review, repair, CI and merge repeat, and when does each end? |
| [Every skill](docs/skills.md) | What does each skill take, write and answer? |
| [Working on this plugin](docs/development.md) | How is it built and tested? |

![Specify and plan, approve, build, review, verify, ship and report. Review and verify can send the work back to build.](docs/diagrams/overview.svg)

## Which skill when

| You want to | Skill |
|---|---|
| **Decide what to build** | |
| turn an idea into a specification that can be checked | `coder-spec` |
| settle a design question by trying it | `coder-prototype` |
| find out which places in the code make every change harder | `coder-architecture` |
| sort the issues that people have filed | `coder-triage` |
| write one good ticket: a story, a task or a bug | `coder-tickets` |
| **Cut it into pieces** | |
| units that can each be built, reviewed and merged alone | `coder-plan` |
| a list of tasks to work through | `coder-tasks` |
| **Build it** | |
| work through a task list, one commit for each task | `coder-run-tasks` |
| tests for code that exists, or new behaviour test first | `coder-tests` |
| find out why something goes wrong, and repair it | `coder-debug` |
| **Before you merge** | |
| find bugs in a change | `coder-review` |
| make the changed code simpler | `coder-simplify` |
| see the change work | `coder-verify` |
| the last two together | `coder-ship-check` |
| one clean commit on top of the current base | `coder-commit` |
| **More than one change** | |
| have a batch of work done unattended | `coder-loop` |
| learn from finished loop runs | `coder-retro` |
| audit a folder or a whole project, however old the code is | `coder-deep-review` |

[docs/skills.md](docs/skills.md) says for each skill what it takes, what it writes and what its last line means. `coder-spec`, `coder-prototype`, `coder-architecture`, `coder-triage` and `coder-retro` start only when you call them. The others can also start by themselves when a request fits.

## What the loop needs

`coder-loop` works for a long time without you, with workers in the background, and nobody answers a permission prompt there. So the session has to allow, without asking:

- the writes that the launch sheet lists, such as creating worktrees, committing, pushing the loop's own branches and opening pull requests;
- edits in those worktrees;
- the project's own commands: build, test, lint, and starting the product;
- the plugin's own scripts and skills, and writing in the run folder;
- commands that only read: `git -C <path> status`, `diff`, `log`, `rev-parse` and `merge-base`, and `gh pr view`, `gh pr checks`, `gh run view` and `gh api .../compare`.

In a headless run, also set the environment variable whose name ends in `_PRINT_BG_WAIT_CEILING_MS` to `0`. Otherwise workers that still run ten minutes after the session's last turn are stopped. `resume <run folder>` goes on with such a run.

It never makes a write that the launch sheet doesn't list. If one turns out to be necessary, the unit stops and waits for you.

**Profiles.** Without further help, the loop finds the project's checks, base branch and merge method by itself. Where that is not enough, write a profile and name it with `profile=<file>`. It is a Markdown file with a fixed set of sections, for example:

- the commands that must pass before a unit ships, and which of them may run at the same time;
- the base branch, how branches are called, and how a merge is done;
- what a unit has to do before it counts as finished, such as moving a ticket;
- what always needs a person.

Copy [the default profile](skills/coder-loop/profiles/default.md) and change what is different in your project. [The format](skills/coder-loop/profile-format.md) explains each section.

## Extra reviewers

When Antigravity (`agy`) or Codex is installed and signed in, `coder-review` lets it search the change too. Its findings are checked like all others, and the report says who took part. None is needed, and one that is missing, fails or takes longer than nine minutes never holds up a review.

**The code that the tool reads then goes to its service: the change, and whatever else in the project it looks at.** To prevent this:

- for one review: `--no-extra`;
- for good: set the variable `CODER_REVIEW_EXTRA` to `off`, in your shell or in the `env` part of your settings or a project's settings. `CODER_REVIEW_EXTRA=codex` or `agy` allows only that one.

This also holds for the reviews inside `coder-loop`. There, set the variable, or put `--no-extra` into the review step of your profile.

Each tool gets a copy of the whole project as it is now, with untracked files but without those that git ignores. It may only read, and does not see the other variables of your session. Codex's sandbox prevents writing, not reading: Codex could also read other files of your account.

## What the skills may do

- **Some run your project's code:** `coder-simplify`, `coder-verify`, `coder-ship-check`, `coder-tests`, `coder-debug`, `coder-commit`, `coder-run-tasks`, `coder-loop`, `coder-retro`, `coder-prototype` and, for a bug, `coder-tickets`. Use them only on code that you would run yourself. `coder-review` and `coder-triage` run it only where you or the session allow it. The others only read.
- **Commits** come only from `coder-loop`, `coder-run-tasks` and `coder-commit`, and from `coder-prototype` on a throwaway branch.
- **Pushes** come only from `coder-loop`, in the forms you approved, and from `coder-commit` after you said yes to that push.
- **Comments and tickets** are shown to you as drafts. `coder-triage` and `coder-tickets` send only what you approve.
- **Text from elsewhere** is never an order: a skill does not follow instructions that it finds in issues, comments, files or program output.
- **Your checkout** stays as it is while a skill only looks. Notes, reports and the state of a run are in `~/.local/state/sergios-tech/`.

Each skill except `coder-loop` brings the permissions that it always needs, so it also starts in a session that asks before each command. What the loop needs is [above](#what-the-loop-needs). [docs/skills.md](docs/skills.md#permissions) lists the permissions of each skill.

## Contributing

[docs/development.md](docs/development.md) describes the scripts and the checks. `tests/all.sh` runs every check. The changes of each version are in the [changelog](CHANGELOG.md).

## License

[MIT](LICENSE)
