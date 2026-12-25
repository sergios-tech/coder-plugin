#!/usr/bin/env bash
# Runs every check of this repository. Exit 0 = all of them pass.
#   tests/all.sh
set -u
cd "$(dirname "$0")" || exit 1
status=0

run() {
  local out
  if out=$("$@" 2>&1); then
    echo "PASS $* ($(printf '%s\n' "$out" | tail -1))"
  else
    status=1
    echo "FAIL $*"
    printf '%s\n' "$out" | sed 's/^/  /'
  fi
}

run ./check.sh
run ./leak-scan.py --commits
run ./originality-check.py
run ./scripts.sh
run ./extra-reviewers.sh
run ./checks.sh
exit "$status"
