#!/usr/bin/env bash
# One review by Antigravity (agy). extra-review.sh calls this; it prepares the folder and the time limit.
#
#   agy-review.sh ready       exit 0 if it can be used, else print why not
#   agy-review.sh variables   the variables it may need to sign in
#   agy-review.sh reading     the line of the prompt that says how it reads files
#   agy-review.sh run PROMPT SCHEMA OUT SECONDS    review the current folder, write JSON to OUT
set -euo pipefail

case ${1:-} in
  ready) command -v agy >/dev/null || { echo 'not installed'; exit 1; } ;;
  variables) echo 'GEMINI_API_KEY GOOGLE_API_KEY' ;;
  reading)
    echo '- Read and search with your file tools. Run no shell command: nobody can approve one here.'
    echo '- Do all of this yourself, in this one turn. Start no subagent and no background task: nobody waits for one.'
    ;;
  run)
    # It may read this folder, for this session only. The folder is not made a trusted one, because then
    # settings and hooks inside the project would count too. What needs more than reading is denied.
    settings=$(printf '{"permissions":{"allow":["read_file(%s)"]}}' "$PWD")
    agy --settings "$settings" --sandbox --disable-slash-commands --output-format json --json-schema "$3" \
      --print-timeout "$5s" --print="$(cat "$2")" >"$4.all"
    # It ends with 0 even if it gave up. The answer that follows the schema is one object inside its report.
    grep -qE '"status": *"SUCCESS"' "$4.all" || { echo 'it did not finish' >&2; exit 1; }
    LC_ALL=C awk '
      { all = all $0 "\n" }
      END {
        at = index(all, "\"structured_output\":")
        if (!at) exit 1
        n = length(all)
        for (i = at + 20; i <= n; i++) {
          c = substr(all, i, 1)
          if (text) { if (c == "\\") { out = out c; i++; c = substr(all, i, 1) } else if (c == "\"") text = 0 }
          else if (c == "\"") text = 1
          else if (c == "{") depth++
          else if (c == "}") depth--
          out = out c
          if (depth == 0 && c == "}") break
        }
        print out
      }' "$4.all" >"$4" || { echo 'it gave no answer in the form that was asked for' >&2; exit 1; }
    ;;
  *) echo 'usage: agy-review.sh ready|variables|reading|run PROMPT SCHEMA OUT SECONDS' >&2; exit 2 ;;
esac
