#!/usr/bin/env bash
# One review by Codex. extra-review.sh calls this; it prepares the folder and the time limit.
#
#   codex-review.sh ready       exit 0 if it can be used, else print why not
#   codex-review.sh variables   the variables it may need to sign in
#   codex-review.sh reading     the line of the prompt that says how it reads files
#   codex-review.sh run PROMPT SCHEMA OUT SECONDS    review the current folder, write JSON to OUT
set -euo pipefail

case ${1:-} in
  ready)
    command -v codex >/dev/null || { echo 'not installed'; exit 1; }
    [ -n "${CODEX_API_KEY:-}" ] || codex login status >/dev/null 2>&1 || { echo 'not signed in'; exit 1; }
    ;;
  variables) echo 'CODEX_HOME CODEX_API_KEY' ;;
  reading) echo '- Read and search with shell commands that only read, such as cat, sed -n, grep and ls. The sandbox refuses the rest.' ;;
  run)
    # Every command it starts runs in a read-only sandbox. The user's settings and rules are left out: they
    # can add tools that write, or let a command leave the sandbox. No session is saved.
    exec codex exec --sandbox read-only --ignore-user-config --ignore-rules --ephemeral --skip-git-repo-check \
      --color never --output-schema "$3" --output-last-message "$4" - <"$2"
    ;;
  *) echo 'usage: codex-review.sh ready|variables|reading|run PROMPT SCHEMA OUT SECONDS' >&2; exit 2 ;;
esac
