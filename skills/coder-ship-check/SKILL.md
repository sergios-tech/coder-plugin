---
name: coder-ship-check
description: 'Use when finished work should be cleaned up and proven to work before it is committed or handed over. Triggers: "ship check", "clean up and verify", "is this ready to commit", "simplify, then verify". Runs coder-simplify on the change, then coder-verify with repairs, and gives one summary. With --report it changes nothing. It does not search for bugs (coder-review does), commits nothing, and is not for a loop that reviews each change, because its edits would miss that review.'
argument-hint: "[what must work] [--recipe <skill name or file>] [--base <ref>] [--dir <path>] [--report]"
allowed-tools: 'Skill(sergios-tech:coder-simplify) Skill(sergios-tech:coder-verify) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/freeze-change.sh" *) Bash(${CLAUDE_PLUGIN_ROOT}/scripts/freeze-change.sh *) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/git-read.sh" *) Bash(${CLAUDE_PLUGIN_ROOT}/scripts/git-read.sh *)'
---

# Check a change before it ships

**Before anything else:** is the platform of this session `win32`? Then stop here, even if a bash tool is at hand:
call no tool, start nothing, and answer only: "The sergios-tech skills need bash, on Linux, macOS or WSL. They
don't run in PowerShell or elsewhere in native Windows. Open a WSL terminal, start your session there and run the
command again. If you don't have WSL yet, `wsl --install` in PowerShell installs it."

Arguments: $ARGUMENTS

Two other skills do the work, one after the other. Each ends with a report and a last line of its own.
For you these are interim results: go on with the next step in the same turn, whatever they say. You are
done only when the summary of step 4 is printed.

Commit nothing, push nothing, and make no edits besides those of the two skills. Nobody can answer a
question on the way: take the narrowest reading and name it in the summary.

## 1. Fix the scope

- **Checkout:** `--dir`, or else the current folder.
- **Before:** run

  ```bash
  "${CLAUDE_PLUGIN_ROOT}/scripts/freeze-change.sh" --dir "<checkout>" --fingerprint
  ```

  The second value it prints is a git tree with every file as it is now, untracked ones included. Keep it
  as `BEFORE`.
- **Base:** `--base`, if given. Otherwise run
  `"${CLAUDE_PLUGIN_ROOT}/scripts/git-read.sh" "<checkout>" status --porcelain`. If it prints anything,
  the uncommitted work is the scope and the base is `HEAD`. If not, the scope is the branch: give neither
  skill a `--base`, and both take the commits since the default branch. If the first value of the
  fingerprint is `none`, the repository has no commit yet: the scope is everything in it, and neither
  skill gets a `--base`.

## 2. Simplify

Invoke the skill `sergios-tech:coder-simplify` with `--dir "<checkout>"`, the base as `--base <base>` if
there is one, and `--report` if you got it. Do not pass on what must work: it would narrow the clean-up.

Keep its last line, what it applied or proposed, and the bugs it noticed. Go on also after `SIMPLIFY
SKIPPED`.

## 3. Verify

Invoke the skill `sergios-tech:coder-verify` with what must work, the same `--dir` and `--base`,
`--recipe` if you got it, and `--fix`. Leave `--fix` out with `--report`.

## 4. Summary

Take the fingerprint again; its second value is `AFTER`. What this run changed, apart from the user's own
edits, is

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/git-read.sh" "<checkout>" diff --stat BEFORE AFTER
```

Report in this order:

- **Blocked on you:** checks that still fail, a reason for a skip that only the user can remove, and bugs
  that the clean-up noticed but left. Or "none".
- **Scope:** uncommitted work, or the branch since which commit, and readings you chose.
- **Changed by this check:** one line for each file that the command above names: what changed, and
  whether to simplify or to repair. Then, once, how to see a file as it was before: `git show
  BEFORE:<path>`, with the value of `BEFORE` written out. If no file changed, only "nothing".
- **Proposed:** with `--report`, the simplifications with `file:line`.
- **Checks:** the `NOTE`, `PASS` and `FAIL` lines of the verification, word for word.
- **Next:** `/sergios-tech:coder-review` with the same `--base`, unless this change was reviewed in this
  conversation. The commit is up to the user.

The last line is the last line of the verification, unchanged and with nothing after it: `VERIFY PASS`,
`VERIFY FAIL (<n> failed)` or `VERIFY SKIPPED (<reason>)`.
