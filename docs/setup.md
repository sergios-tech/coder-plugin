# Setup

From nothing to a first unattended run. The single skills work right after step 1. Steps 3 to 6 are only for `coder-loop`.

1. [Install](#1-install)
2. [Check that it works](#2-check-that-it-works)
3. [Prepare your project](#3-prepare-your-project)
4. [Give the loop its permissions](#4-give-the-loop-its-permissions)
5. [Write a profile, if you need one](#5-write-a-profile-if-you-need-one)
6. [Do a first run](#6-do-a-first-run)

Then: [runs without a screen](#runs-without-a-screen), [settings](#settings), [where everything is kept](#where-everything-is-kept), [update and remove](#update-and-remove), [when something doesn't work](#when-something-doesnt-work).

## 1. Install

| You need | For |
|---|---|
| Linux, macOS or WSL, with bash 3.2 or newer (not PowerShell or Git Bash in native Windows) | everything |
| `git` | everything |
| [`gh`](https://cli.github.com/), signed in (`gh auth status`) | GitHub issues and pull requests |
| your project's own tools, such as `node` or `python3` | skills that run your code |

In a session, type:

```text
/plugin install sergios-tech --marketplace sergios-tech/plugins
```

If your version doesn't know `--marketplace` yet:

```text
/plugin marketplace add sergios-tech/plugins
/plugin install sergios-tech@sergios-tech
```

Do you already have the marketplace from `sergios-tech/code-display`, for example because of Code Display? Then leave out `--marketplace`; otherwise you get [an error](#cannot-add-marketplace-sergios-tech):

```text
/plugin install sergios-tech@sergios-tech
```

## 2. Check that it works

Type `/coder-`. The 18 skills are listed. If they aren't, type `/reload-plugins` or start a new session.

Then try one that changes nothing. In a project with a small uncommitted change:

```text
/sergios-tech:coder-review low
```

The last line of the answer is `REVIEW PASS` or `REVIEW FINDINGS (...)`. `REVIEW SKIPPED` means that there was no change to look at.

## 3. Prepare your project

The loop trusts your project's own checks. The better they are, the more you can leave to it.

- **Checks it can find.** It looks for `test`, `lint`, `typecheck` and `build` in the root `package.json` or `Makefile`, and for the commands that your project's agent instruction file names as checks before a commit. Without a test command, it falls back to the usual one for Python, .NET, Go or Rust.
- **Checks that are green now.** A check that is already red on the main branch stops each unit that reaches it. The loop doesn't repair what a unit didn't break.
- **A remote on GitHub,** for pull requests and merges. Without one, units stay on local branches. Another host needs [a profile](#5-write-a-profile-if-you-need-one).
- **A way to start the product.** `coder-verify` runs it as a user would. If starting it takes more than the usual command, write the steps into a file, a *recipe*, and pass it with `--recipe <file>`:

```markdown
# How to run the shop

1. Start the database: `docker compose up -d db`, and wait for "ready to accept connections".
2. Start the server: `npm run dev`. It is up when `curl -s localhost:3000/health` prints `ok`.
3. Sign in as `demo` with the password from `.env.example`.
4. When you are done, stop the server and run `docker compose down`.
```

## 4. Give the loop its permissions

Its workers run in the background, where nobody answers a permission prompt. What isn't allowed beforehand fails there. There are two ways.

**A session mode that runs without routine prompts.** Start your session with `--permission-mode auto`. Each action is then compared with what you asked for, and each worker is given the commands that you approved, word for word. This is the simpler way.

**A list of rules** in the `permissions` part of your settings. This is a start for a Node project; adapt it to your commands:

```json
{
  "permissions": {
    "allow": [
      "Edit(~/.local/state/sergios-tech/**)",
      "Bash(npm ci)",
      "Bash(npm run *)",
      "Bash(git -C * status *)",
      "Bash(git -C * diff *)",
      "Bash(git -C * log *)",
      "Bash(git -C * fetch origin *)",
      "Bash(git -C * worktree *)",
      "Bash(git -C * add *)",
      "Bash(git -C * commit *)",
      "Bash(gh pr view *)",
      "Bash(gh pr checks *)",
      "Bash(gh pr create --draft *)"
    ]
  }
}
```

Know what you allow:

- **A `*` stands for anything, also for further options.** `git -C * push *` would allow every push, a forced one to the main branch too. The loop itself pushes only its own branches, but a rule can't tell that apart.
- **The list is not complete.** Your launch sheet names every kind of write under "Writes". Compare the two before you approve; `dry-run` prints the sheet without starting anything.
- **Every part of a joined command must be allowed,** so `cd <folder> && npm run test` needs both.

Whichever way you choose, protect the main branch on the server as well. That holds whatever happens on your computer.

The whole list of what must be allowed is in the README under [What the loop needs](../README.md#what-the-loop-needs).

## 5. Write a profile, if you need one

A profile tells the loop what is special about your project. You need none for a GitHub repository with ordinary checks. Write one if any of these is true:

- your code is not on GitHub, or a merge queue does the merging;
- branches start from something other than the default branch;
- some checks must never run at the same time, for example because they share a database or a port;
- the checks can't be found by themselves, or `coder-verify` needs a recipe;
- a ticket has to be moved when the work is merged;
- something must always wait for a person.

Copy [the default profile](../skills/coder-loop/profiles/default.md) and change what differs. All eleven sections stay, in this order; one without content says `None.`

| Section | Answers |
|---|---|
| `## Lanes` | Which repositories may be changed? One worktree for each unit, or the main clone? What may run side by side? |
| `## Bases` | Where does a branch start, and what is it called? |
| `## Run folder` | Where is the state of a run kept? |
| `## Stages` | What runs in each stage, when has it passed, and which lock does it hold? |
| `## Review` | Which review, how strict, how many rounds? |
| `## Ship and merge` | How is a pull request opened, watched and merged? |
| `## Done transition` | What happens to the ticket or issue afterwards? |
| `## Pre-approvable writes` | Which exact commands may one approval cover? |
| `## Hard stops` | What always waits for you? |
| `## Gate answers` | How are the questions of the single skills answered? |
| `## House rules` | What must every worker know? |

[The format](../skills/coder-loop/profile-format.md) explains each entry. Use the profile with `profile=<file>`, and look at the result with `dry-run` first.

## 6. Do a first run

Begin with one or two small units, and with `ship=local`. Then nothing leaves your computer.

```text
/sergios-tech:coder-loop <your PLAN.md or TASKS.md> ship=local dry-run
```

Read the launch sheet: are the units, their order and the checks right? If so, start the run without `dry-run` and answer `Approve`. When it has finished, look at the branches. Go on to `ship=pr` when you like what you see, and to `ship=merge` when you would have merged those pull requests yourself.

A run takes many agents: each unit is written, reviewed from several viewpoints, checked and run. Two small units tell you what that costs in your project.

## Runs without a screen

A session started with `-p` can't ask you anything. So approve first, then let it work:

1. In an ordinary session, make the run and stop before the start: `/sergios-tech:coder-loop <source> ship=pr dry-run`. It prints the run folder.
2. Approve it there: `/sergios-tech:coder-loop approve <run folder>`.
3. Set the environment variable whose name ends in `_PRINT_BG_WAIT_CEILING_MS` to `0`. Otherwise workers that are still busy ten minutes after the session's last turn are stopped. The session's error output shows the full name when that happens.
4. Start it: your session's command with `-p "/sergios-tech:coder-loop resume <run folder>" --permission-mode auto`.

If a unit has a question meanwhile, answer it from any ordinary session: `/sergios-tech:coder-loop answer <run folder>`. The run goes on by itself. Most questions wait as long as you need. One has a time limit: before a merge, a criterion met only in part waits 33 minutes, then the loop tries to repair it. Only what is still not met after that is merged with the remark `Not met`.

## Settings

| What | How | Default |
|---|---|---|
| Extra reviewers, which send the code to their services | the variable `CODER_REVIEW_EXTRA`: `off`, or the name of the only one to use. For one review: `--no-extra` | all that are installed and signed in |
| Units at the same time | `parallel=<1-3>` | 3 |
| Who answers questions during a run | `recommendations`: the recommended answer is taken and written down, except for hard stops and, for 33 minutes, a criterion met only in part before a merge | you do |
| How far a run goes | `ship=local`, `ship=pr` or `ship=merge` | it asks |
| The loop's knowledge of your project | `profile=<file>` | the default profile |

[Extra reviewers](../README.md#extra-reviewers) says what these tools get to see.

## Where everything is kept

Notes, reports and the state of runs are outside your project:

| Folder in `~/.local/state/sergios-tech/` | Holds |
|---|---|
| `loops/<project>-<source>/` | one run of the loop, with its worktrees |
| `tasks/` | specifications, plans, task lists, reports and drafts |
| `audits/` | audits of `coder-deep-review` |
| `prototypes/` | worktrees of `coder-prototype` |

Before you delete the folder of a run, remove its worktrees with the commands from its final report. Otherwise git still believes that they exist; `git worktree prune` repairs that.

## Update and remove

- **Update:** type `/plugin`, open the plugin on the tab "Installed", and choose "Update now". A session that is running keeps the version it started with.
- **Remove:** the same place, "Uninstall". The folder above stays until you delete it.

## When something doesn't work

| What you see | Why | What helps |
|---|---|---|
| `/coder-` lists nothing | the session doesn't know the plugin yet | `/reload-plugins`, or a new session |
| `The sergios-tech skills need bash` | the session runs in native Windows, for example from PowerShell | start it in a WSL terminal; `wsl --install` installs WSL. Install the plugin there too |
| The loop ends without a question and names `approve` | the session can't ask | [approve it](#runs-without-a-screen) in an ordinary session |
| `no checkable requirement` | the unit doesn't say what will be true afterwards | add a result that someone could check, such as "an empty list exports a file with only the header" |
| `lane <name> has no local clone` | the repository isn't on this computer | clone it beside the project you start from |
| `CONDUCTOR busy` | another session is driving this run | go on there, or close it and `resume` here |
| Workers stop about ten minutes after the last answer | the limit for background work | the variable under [runs without a screen](#runs-without-a-screen) |
| A unit is parked: `gate ... red on base` | the check also fails without the change | repair it on the main branch, then `resume <run folder> retry=<unit>` |
| Every merge is parked although all is green | the branch requires a merge queue, which the default profile doesn't use | a profile that names the queue, or merge yourself with `Merge: outside`, see [holding a run](how-the-loop-works.md#holding-a-run) |
| `PR branch has commits the run did not push` | somebody else pushed to that branch | look at those commits first; the loop never overwrites them |
| The session or the computer went down | | `/sergios-tech:coder-loop resume`: finished stages are not repeated |

### Cannot add marketplace "sergios-tech"

The full message is:

```text
Cannot add marketplace "sergios-tech": its source doesn't match its extraKnownMarketplaces entry in user or managed settings; add it from the source that entry lists, or change the entry.
```

You already have this marketplace from its older address, `sergios-tech/code-display`, usually because of Code Display. Both addresses use the name `sergios-tech`, and only one address per name is accepted. Close the dialog with Esc and install without `--marketplace`:

```text
/plugin marketplace update sergios-tech
/plugin install sergios-tech@sergios-tech
/reload-plugins
```

You can keep the older address: both offer the same plugins in the same versions. If the plugin is already installed, there is nothing to install: type `/sergios-tech:` and see whether the skills appear.

To switch to the new address anyway, remove the old marketplace first. **That also uninstalls every plugin that came from it, Code Display included, and deletes their saved options.**

```text
/plugin marketplace remove sergios-tech
/plugin marketplace add sergios-tech/plugins
/plugin install sergios-tech@sergios-tech
```

If you use Code Display, install it again: `/plugin install st-code-display@sergios-tech`.

Next: [how to use it](usage.md).
