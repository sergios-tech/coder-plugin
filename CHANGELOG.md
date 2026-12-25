# Changelog

All notable changes to this project are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- **`coder-review`**: searches a change for bugs from several viewpoints, then has each finding
  checked by someone who did not raise it. `--fix` repairs the proven ones.
- **`coder-simplify`**: makes changed code easier to maintain without changing its behaviour, and
  undoes any edit that breaks a check.
- **`coder-verify`**: runs the product as its user would and reports what happened. `--fix` repairs
  failures.
- **`task-executor`**: an agent that does one task from a list in a context of its own, proves it with
  a check, and returns a short summary.
- **`scripts/freeze-change.sh`** captures the change for all three skills, and
  **`scripts/git-read.sh`** gives them git for reading only.
- **Checks** in `tests/`, all run by `tests/all.sh`: the form of skills and agents, private details in files
  and commits, wording shared with other authors, and tests for the scripts and for the checks.
