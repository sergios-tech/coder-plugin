#!/usr/bin/env bash
# Tests scripts/extra-review.sh with stand-ins for Antigravity (agy) and Codex. Nothing is sent anywhere.
#   tests/extra-reviewers.sh
# shellcheck disable=SC2016,SC2028
set -u
here=$(cd "$(dirname "$0")/../scripts" && pwd)
SH=${SH:-bash}
tmp=$(cd "$(mktemp -d)" && pwd)
mkdir "$tmp/tmp" "$tmp/bin" "$tmp/home"
# Started from a git hook, the tests would otherwise work on the repository that git's variables name.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars) GIT_SSH_COMMAND
export TMPDIR=$tmp/tmp GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1 HOME=$tmp/home
git config --global user.email test@example.com
git config --global user.name test
git config --global init.defaultBranch main
unset CODER_REVIEW_EXTRA CODEX_API_KEY GEMINI_API_KEY GOOGLE_API_KEY
plain=/usr/bin:/bin:$(dirname "$(command -v git)"):$(dirname "$(command -v "$SH")")
passed=0 failed=0
check() { # name, actual, expected
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "FAIL $1: got '$2', want '$3'"; fi
}

mkdir "$tmp/repo"; cd "$tmp/repo" || exit 1
git init -q; echo old > file; mkdir sub; echo x > sub/x; git add -A; git commit -qm one
echo new > file; echo brandnew > 'new file'; before=$(git status --porcelain; cat file)
freeze() { rm -rf "${tmp:?}/run"; "$SH" "$here/freeze-change.sh" --dir "$tmp/repo" --out "$tmp/run" > /dev/null; }
extra() { PATH=$tmp/bin:$plain "$SH" "$here/extra-review.sh" "$@" 2>&1; }
both() { freeze; extra start "$tmp/run" "$tmp/repo" "${1:-}" > "$tmp/started"; extra wait "$tmp/run" > "$tmp/found"; }
state() { sed -n "s/^== $1: //p" "$tmp/found"; }
fake() { # name; the body comes from the input. Its arguments are in "$tmp/<name>.args", one per line
  { echo '#!/usr/bin/env bash'; echo "seen=$tmp/$1"; echo 'printf "%s\n" "$@" > "$seen.args"; env > "$seen.env"; pwd > "$seen.pwd"'; cat; } > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"
}
one='{"change_read":true,"findings":[{"file":"file","line":1,"claim":"a \"quoted\" } claim","trigger":"t","doubt":"d"}],"not_read":[]}'
good_codex() { fake codex <<END
[ "\$1" != login ] || exit 0
cat > "\$seen.prompt"; ls -A . project > "\$seen.files"; cat project/file 'project/new file' > "\$seen.content"
while [ "\$1" != --output-last-message ]; do shift; done
printf '%s\n' '$one' > "\$2"
END
}
good_agy() { fake agy <<END
printf '%s' '{"status":"SUCCESS","response":"text with \"structured_output\" and } in it","json_schema":{"properties":{"claim":{},"findings":{}}},"structured_output":$one,"usage":{"n":1}}'
END
}

both
check "none installed" "$(state agy), $(state codex)" "not used (not installed), not used (not installed)"

good_codex; both 'Say it $HOME "loudly"'
check "one of them" "$(state agy), $(state codex)" "not used (not installed), took part, 1 candidates"
check "its answer is printed" "$(grep -cF "$one" "$tmp/found")" 1
check "it is started at once" "$(grep -c '^codex: started' "$tmp/started")" 1
check "it gets the change and the project" "$(paste -sd, "$tmp/codex.files" | tr -s ,)" ".:,change.patch,project,project:,file,new file,sub"
check "it gets the files as they are now" "$(paste -sd, "$tmp/codex.content")" "new,brandnew"
check "the change is in the prompt" "$(grep -c '^+brandnew$' "$tmp/codex.prompt")" 1
check "the intent is in the prompt" "$(grep -cF 'Say it $HOME "loudly"' "$tmp/codex.prompt")" 1
check "it works outside the checkout" "$(grep -c "^$tmp/tmp/" "$tmp/codex.pwd")" 1
check "read-only, and no switch that skips approvals" "$(grep -cx 'read-only' "$tmp/codex.args") $(grep -c 'dangerously' "$tmp/codex.args")" "1 0"
check "the copy is removed" "$(find "$tmp/tmp" -mindepth 1 -maxdepth 1 -name 'extra-review.*' | grep -c .)" 0

good_agy; SECRET_TOKEN=hunter2 GEMINI_API_KEY=mine both
check "both" "$(state agy), $(state codex)" "took part, 1 candidates, took part, 1 candidates"
check "its answer is cut out whole" "$(grep -cxF "$one" "$tmp/found")" 2
check "other secrets are kept from them" "$(cat "$tmp/agy.env" "$tmp/codex.env" | grep -c hunter2)" 0
check "what it signs in with is passed on" "$(grep -c '^GEMINI_API_KEY=mine$' "$tmp/agy.env") $(grep -c '^GEMINI_API_KEY' "$tmp/codex.env")" "1 0"
check "it may read its folder, and no more" "$(grep -c '^{"permissions":{"allow":\["read_file(.*/here)"\]}}$' "$tmp/agy.args") $(grep -c 'dangerously\|trusted' "$tmp/agy.args")" "1 0"

CODER_REVIEW_EXTRA=off both; check "turned off" "$(state agy), $(state codex)" "not used (turned off), not used (turned off)"
CODER_REVIEW_EXTRA=codex both; check "only one wanted" "$(state agy), $(state codex)" "not used (turned off), took part, 1 candidates"

echo '[ "$1" != login ] || exit 1' | fake codex; both; check "not signed in" "$(state codex), $(state agy)" "not used (not signed in), took part, 1 candidates"
echo '[ "$1" != login ] || exit 0; echo "quota is used up" >&2; exit 1' | fake codex; both; check "it fails" "$(state codex), $(state agy)" "failed (quota is used up), took part, 1 candidates"
good_codex; echo 'exit 7' | fake agy; both; check "it fails without a word, the next one still counts" "$(state agy), $(state codex) $(grep -cF "$one" "$tmp/found")" "failed (it ended with exit 7 and no message), took part, 1 candidates 1"
good_agy; echo '[ "$1" != login ] || exit 0' | fake codex; both; check "it says nothing" "$(state codex)" "failed (no usable answer)"
good_codex; sed 's/"change_read":true/"change_read":false/' "$tmp/bin/codex" > "$tmp/c" && cat "$tmp/c" > "$tmp/bin/codex"; both
check "it could not read the change" "$(state codex)" "failed (it could not read the change)"
echo 'echo "{\"status\":\"SUCCESS\",\"response\":\"I am waiting\",\"json_schema\":{\"claim\":{}}}"' | fake agy; both
check "it ends without an answer" "$(state agy)" "failed (it gave no answer in the form that was asked for)"
echo 'echo "{\"status\":\"ERROR\",\"structured_output\":{\"findings\":[]}}"' | fake agy; both; check "it gives up" "$(state agy)" "failed (it did not finish)"

echo '[ "$1" != login ] || exit 0; trap "" TERM; sleep 60 & echo $! > "$seen.child"; wait; sleep 60' | fake codex; good_agy
CODER_REVIEW_EXTRA_SECONDS=2 both
check "one hangs, the other counts" "$(state codex), $(state agy)" "failed (no answer within 2 seconds), took part, 1 candidates"
sleep 1; check "what it had started is stopped" "$(kill -0 "$(cat "$tmp/codex.child")" 2>/dev/null || echo gone)" gone

good_codex; freeze; i=0; while [ "$i" -lt 9000 ]; do i=$((i + 1)); echo "+a long line of the patch"; done >> "$tmp/run/change.patch"
extra start "$tmp/run" "$tmp/repo" > /dev/null; extra wait "$tmp/run" > "$tmp/found"
check "a long change is a file" "$(state codex) $(grep -c 'a long line' "$tmp/codex.prompt") $(grep -c 'in the file change.patch' "$tmp/codex.prompt")" "took part, 1 candidates 0 1"

check "the checkout is as it was" "$(git status --porcelain; cat file)" "$before"
wrong() { local rc=0; extra "$@" > /dev/null || rc=$?; echo "$rc"; }
check "wrong calls" "$(wrong) $(wrong start "$tmp/run") $(wrong start "$tmp" "$tmp/repo") $(wrong start "$tmp/run" "$tmp/none") $(wrong stop "$tmp/run") $(CODER_REVIEW_EXTRA_SECONDS=1m wrong wait "$tmp/run")" "2 2 2 2 2 2"

echo "$passed passed, $failed failed ($tmp)"
[ "$failed" -eq 0 ]
