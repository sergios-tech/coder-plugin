#!/usr/bin/env bash
# Tests the checks themselves: each must fail on a planted example and pass without it.
#   tests/checks.sh
# The planted files stay in the temporary folder that the last line names. Credentials and
# addresses are put together here, so that this file holds none of them itself.
set -u
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
# Started from a git hook, the tests would otherwise work on the repository that git's variables name.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars) GIT_SSH_COMMAND
export GIT_CONFIG_GLOBAL=$tmp/gitconfig GIT_CONFIG_NOSYSTEM=1
passed=0 failed=0

check() { # name, actual, expected
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "FAIL $1: got '$2', want '$3'"; fi
}
result() { # exit code and the kinds or rules that were reported
  local out rc=0
  out=$("$@" 2>/dev/null) || rc=$?
  echo "$rc $(printf '%s\n' "$out" | sed -nE 's/^LEAK .*: (email address|home folder|IP address|internal host|id|ticket key|credential|private name): .*/\1/p' | sort -u | paste -sd, -)"
}
code() { local rc=0; "$@" >/dev/null 2>&1 || rc=$?; echo "$rc"; }

# ---- leak-scan.py
printf '# made-up names\nacme\nwidget[0-9]+\n' > "$tmp/private.txt"
scan() { "$here/leak-scan.py" --private "$tmp/private.txt" "$@"; }
planted=0
plant() { # expected kind, text
  planted=$((planted + 1))
  printf 'before\n%s\nafter\n' "$2" > "$tmp/plant-$planted.md"
  check "leak: $2" "$(result scan "$tmp/plant-$planted.md")" "1 $1"
}
clean() { printf '%s\n' "$1" > "$tmp/clean.md"; check "no leak: $1" "$(result scan "$tmp/clean.md")" "0 "; }
at=@ long=$(printf 'a1B2%.0s' 1 2 3 4 5 6 7 8 9 10)

plant "email address" "write to jane.doe${at}company.com"
plant "home folder" "see /home""/jane/notes"
plant "home folder" "see /Users""/jane/notes"
plant "IP address" "the server is 10.20.""30.40."
plant "internal host" "open build.""corp/login"
plant "internal host" "open db-1.""internal:5432"
plant "id" "cloud 01234567-89ab-""cdef-0123-456789abcdef"
plant "id" "GET /api/projects/""4711/jobs"
plant "ticket key" "fixes PROJ""-123"
plant "credential" "gh""p_$long"
plant "credential" "gl""pat-$long"
plant "credential" "AK""IAABCDEFGHIJKLMNOP"
plant "credential" "s""k-$long"
plant "credential" "Authorization: Bear""er $long"
plant "credential" "postgres:/""/admin:hunter2${at}db/app"
plant "credential" "-----BEGIN RSA PRIV""ATE KEY-----"
plant "private name" "made for Acme"
plant "private name" "runs on WIDGET42"
clean "KEY-12, AC-3, UTF-8, SHA-256, ISO-8601 and version 2.1.300"
clean "127.0.0.1, 0.0.0.0, 192.0.2.7, me@example.com, git@github.com:a/b, fixture@example.invalid"
clean "/home/user/x, /home/<user>/x, settings.local.json, http://localhost:3000, A-Z0-9, https://a.b/c@d"

echo ok > "$tmp/acme.md"
check "a private file name" "$(result scan "$tmp/acme.md")" "1 private name"
check "a credential is not printed in full" "$(scan "$tmp/plant-10.md" | grep -c "$long")" 0
check "no private list" "$(code "$here/leak-scan.py" --private "$tmp/none.txt" "$tmp/clean.md")" 2
printf '# only a comment\n' > "$tmp/empty.txt"
check "an empty private list" "$(code "$here/leak-scan.py" --private "$tmp/empty.txt" "$tmp/clean.md")" 2
check "a broken private list" "$(printf '(\n' > "$tmp/bad.txt"; code "$here/leak-scan.py" --private "$tmp/bad.txt" "$tmp/clean.md")" 2
check "a missing file" "$(code scan "$tmp/nope.md")" 2
check "a missing file beside a clean one" "$(code scan "$tmp/clean.md" "$tmp/nope.md")" 2

# A copy of the scan in a repository of its own, to read its files and commits.
repo=$tmp/repo
mkdir -p "$repo/tests" && cp "$here/leak-scan.py" "$repo/tests/"
history() { result "$repo/tests/leak-scan.py" --private "$tmp/private.txt" "$@"; }
cd "$repo" && git init -q -b main && git config user.name "Fixture" && git config user.email fixture@example.invalid
echo fine > a && git add -A && git commit -qm "First commit"
check "clean files and commits" "$(history --commits)" "0 "
echo acme > ignored.log && echo '*.log' > .gitignore && echo acme > untracked
check "an untracked file, but not an ignored one" "$("$repo/tests/leak-scan.py" --private "$tmp/private.txt" | grep -c '^LEAK')" 1
echo fine > untracked && git add -A && git commit -qm "Second commit"
echo "for acme" > a && git commit -qam "Third commit" && echo fine > a && git commit -qam "Fourth commit"
check "a leak that a later commit removed: files" "$(history)" "0 "
check "a leak that a later commit removed: commits" "$(history --commits)" "1 private name"
git checkout -q --orphan message && git commit -qm "Ask jane.doe${at}company.com" && git branch -qD main
check "a leak in a commit message" "$(history --commits)" "1 email address"
git checkout -q --orphan author && git -c user.name=Acme commit -qm "Clean message" && git branch -qD message
check "a private name as the author" "$(history --commits)" "1 private name"
git checkout -q --orphan public && git -c user.email="jane.doe${at}company.com" commit -qm "Clean message" && git branch -qD author
check "the author's own address is public" "$(history --commits)" "0 "
git tag light
check "a tag without a message" "$(history --commits)" "0 "
git tag -a v1 -m "First version" -m "Made for Acme"
check "a private name in the message of a tag" "$(history --commits)" "1 private name"
check "a tag is read only with the commits" "$(history)" "0 "
git tag -f -a v1 -m "First version" -m "Ask jane.doe${at}company.com" >/dev/null
check "an address in the message of a tag" "$(history --commits)" "1 email address"
git -c user.name=Acme tag -f -a v1 -m "First version" >/dev/null
check "a private name as the author of a tag" "$(history --commits)" "1 private name"
git -c user.email="jane.doe${at}company.com" tag -f -a v1 -m "First version" >/dev/null
check "the address of a tag's author is public" "$(history --commits)" "0 "
git tag acme-1
check "a private name as the name of a tag" "$(history --commits)" "1 private name"
git tag -d acme-1 v1 light >/dev/null
printf 'acme\nwidget\tdocs/w.md b\n' > "$tmp/private.txt"; mkdir docs; echo widget > docs/w.md; echo widget > b; git add -A; git commit -qm "Name it where it is allowed"
check "a name where it is allowed" "$(history --commits)" "0 "
echo acme > b; check "another name there" "$(history)" "1 private name"
echo fine > b; echo widget > docs/other.md; check "a name in another file" "$(history)" "1 private name"
rm docs/other.md; git commit -qam "A widget"; check "an allowed name in a commit message" "$(history --commits)" "1 private name"
cd "$tmp" || exit 1

# ---- originality-check.py
mkdir "$tmp/theirs" "$tmp/no-text"
cat > "$tmp/theirs/skill.md" <<'EOF'
When the kettle whistles twice before noon, the lighthouse keeper must fold every blue map
and place it under the third stair, where the cat will not find it until spring.
EOF
echo "$tmp/theirs" > "$tmp/sources.txt"
compare() { "$here/originality-check.py" --sources "$tmp/sources.txt" "$@"; }
printf 'Our own words.\n\nThe lighthouse keeper must fold every BLUE map,\nand place it: under the third stair.\n' > "$tmp/copied.md"
printf 'The keeper of the lighthouse folds maps and hides them from the cat under a stair.\n' > "$tmp/ours.md"
check "a copied paragraph" "$(code compare "$tmp/copied.md")" 1
check "where it starts" "$(compare "$tmp/copied.md" | grep -c "copied.md:3 (15 words)")" 1
check "our own wording" "$(code compare "$tmp/ours.md")" 0
check "a shorter run" "$(code compare --words 16 "$tmp/copied.md")" 0
echo "the lighthouse keeper must fold every blue map and place it under the third stair" > "$tmp/allow.txt"
check "a reviewed phrase" "$(code compare --allow "$tmp/allow.txt" "$tmp/copied.md")" 0
check "no list of sources" "$(code "$here/originality-check.py" --sources "$tmp/none.txt" "$tmp/ours.md")" 2
printf '%s\n%s\n' "$tmp/theirs" "$tmp/no-text" > "$tmp/sources-2.txt"
check "a source without text" "$(code "$here/originality-check.py" --sources "$tmp/sources-2.txt" "$tmp/ours.md")" 2

# ---- check.sh
plugin=$tmp/plugin
mkdir -p "$plugin/.claude-plugin" "$plugin/scripts" "$plugin/agents"
echo '{"name": "acme-tools"}' > "$plugin/.claude-plugin/plugin.json"
touch "$plugin/scripts/run.sh" "$plugin/agents/helper.md"
notice=$(sed -n '/^WINDOWS = """/,/^"""$/p' "$here/check.sh" | sed '1s/^WINDOWS = """//; $d')
skill() { # folder, body, name, description
  mkdir -p "$plugin/skills/$1/references"
  echo "# More" > "$plugin/skills/$1/references/more.md"
  printf -- '---\nname: %s\ndescription: %s\n---\n\n# Title\n\n%s\n\n%s\n' "${3-$1}" "${4-Use when testing.}" "$notice" "$2" > "$plugin/skills/$1/SKILL.md"
}
form() { "$here/check.sh" skill "$plugin/skills/$1"; }
bad() { check "skill: $1" "$(form "$1" | grep -c "$2")" 1; check "skill: $1 fails" "$(code form "$1")" 1; }
# shellcheck disable=SC2016
{
  skill coder-good 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/run.sh`, read `references/more.md` and [more](references/more.md), `${CLAUDE_SKILL_DIR}/references/more.md`, then `acme-tools:helper` and `acme-tools:coder-good`. The project has a `README.md` and `docs/guide.md`.'
  check "skill: good" "$(form coder-good)" "PASS $plugin/skills/coder-good"
  skill coder-script 'Run ${CLAUDE_PLUGIN_ROOT}/scripts/gone.sh.' && bad coder-script 'gone.sh'
  skill coder-own-file 'Read ${CLAUDE_SKILL_DIR}/references/gone.md.' && bad coder-own-file 'gone.md'
  skill coder-link 'Read [this](references/gone.md).' && bad coder-link 'gone.md'
  skill coder-no-folder 'Read [this](references/gone.md), `profiles/lost.md` and [that](docs/away.md). The project has `docs/guide.md`.'
  rm -r "$plugin/skills/coder-no-folder/references"
  check "skill: files in folders that it doesn't have" "$(form coder-no-folder | sed 's/.*: //' | paste -sd' ' -)" "docs/away.md profiles/lost.md references/gone.md"
  skill coder-sibling 'Then run acme-tools:coder-gone.' && bad coder-sibling 'acme-tools:coder-gone'
  skill other 'Text.' && bad other 'does not start with coder-'
  skill coder-renamed 'Text.' coder-old && bad coder-renamed 'differs from its folder'
  skill coder-described 'Text.' coder-described 'Tests things.' && bad coder-described 'Use when'
  skill coder-asking 'Text.' coder-asking "$(printf 'Use when testing.\nallowed-tools: Read AskUserQuestion')" && bad coder-asking 'lists AskUserQuestion'
  skill coder-argument 'awk "{print $1}"' && bad coder-argument 'line 13 has a'
  skill coder-credit 'Co-Authored-''By: someone' && bad coder-credit 'banned text'
  notice='' skill coder-windows 'Text.' && bad coder-windows 'notice for native Windows'
  skill coder-long "$(yes line | head -500)" && bad coder-long 'at most 500'
}
agent() { # file name, body, name, description
  printf -- '---\nname: %s\ndescription: %s\n---\n\n%s\n' "${3-$1}" "${4-Does one thing.}" "$2" > "$plugin/agents/$1.md"
  "$here/check.sh" agent "$plugin/agents/$1.md"
}
# shellcheck disable=SC2016
{
  check "agent: good" "$(agent worker 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/run.sh`.')" "PASS $plugin/agents/worker.md"
  check "agent: a missing file" "$(agent worker 'Run `${CLAUDE_PLUGIN_ROOT}/scripts/gone.sh`.' | grep -c 'gone.sh')" 1
  check "agent: another name" "$(agent worker 'Text.' helper | grep -c 'differs from its file name')" 1
  check "agent: no description" "$(agent worker 'Text.' worker '' | grep -c 'description missing')" 1
  check "agent: a credit line" "$(agent worker 'Co-Authored-''By: someone' | grep -c 'banned text')" 1
}
headings='Lanes|Bases|Run folder|Stages|Review|Ship and merge|Done transition|Pre-approvable writes|Hard stops|Gate answers|House rules'
printf '%s\n' "$headings" | tr '|' '\n' | sed 's/^/## /' > "$tmp/profile.md"
check "profile: good" "$(code "$here/check.sh" profile "$tmp/profile.md")" 0
sed '/Hard stops/d' "$tmp/profile.md" > "$tmp/profile-2.md"
check "profile: a missing heading" "$("$here/check.sh" profile "$tmp/profile-2.md" | grep -c 'missing: Hard stops')" 1

# ---- the test scripts themselves
for script in "$here"/*.sh; do
  first=$(grep -E '(^|[^[:alnum:]_./-])git ' "$script" | grep -v '^ *#' | head -n 1)
  case $first in
    '' | 'unset $(git rev-parse --local-env-vars) GIT_SSH_COMMAND') this=yes ;; *) this="no, it starts with: $first" ;;
  esac
  check "${script##*/} lets go of the caller's repository before it uses git" "$this" yes
done
for script in "$here"/fixtures/make-*.sh; do
  check "${script##*/} is run by a test" "$(cat "$here/checks.sh" "$here/scripts.sh" | grep -v '^ *#' | grep -q "fixtures/${script##*/}" && echo yes)" yes
done

# ---- fixtures
"$here/fixtures/make-repo.sh" "$tmp/calc" >/dev/null
check "fixture repository passes its tests" "$(cd "$tmp/calc" && code python3 -B -m unittest)" 0
check "fixture repository is clean" "$(git -C "$tmp/calc" status --porcelain)" ""
for kind in planted --clean; do
  # shellcheck disable=SC2086
  "$here/fixtures/make-run-folder.sh" ${kind#planted} "$tmp/run$kind" >/dev/null
  cd "$tmp/run$kind/ledger" || exit 1
  check "run fixture $kind passes its tests and its unused check" "$(code python3 -B -m unittest) $(code python3 -B tools/check_docs.py)" "0 0"
  check "run fixture $kind is clean" "$(git status --porcelain)" ""
done
check "run fixture: places without an encoding" "$(grep -rcE '(open|_text)\(' "$tmp/runplanted/ledger/ledger" --include=*.py | grep -c ':[1-9]') $(grep -rE '(open|_text)\(' "$tmp/runplanted/ledger/ledger" --include=*.py | grep -vc encoding)" "5 2"
cd "$tmp/runplanted/ledger" && git checkout -q --detach A-export-entries-as-csv~1
check "run fixture: the unused check sees the mistake" "$(python3 -B tools/check_docs.py)" "docs/reports.md does not list csv_export"
cd "$tmp" || exit 1

for kind in wrong works flaky slow; do
  "$here/fixtures/make-bug-repo.sh" "$kind" "$tmp/$kind" >/dev/null
  check "bug repository passes its tests: $kind" "$(cd "$tmp/$kind" && code python3 -B -m unittest)" 0
  check "bug repository is clean: $kind" "$(git -C "$tmp/$kind" status --porcelain)" ""
done
for kind in python angular; do
  "$here/fixtures/make-audit-repo.sh" "$kind" "$tmp/audit-$kind" >/dev/null
  check "audit repository is clean: $kind" "$(git -C "$tmp/audit-$kind" status --porcelain)" ""
  check "audit repository does not say what is planted: $kind" "$(grep -rliE 'planted|defect|audit|bug|fixme|todo' "$tmp/audit-$kind" --exclude-dir=.git)" ""
done
check "audit repository passes its tests" "$(cd "$tmp/audit-python" && code python3 -B -m unittest)" 0
check "audit repository: one mistake in five places" "$(grep -rhoF 'date.today()' "$tmp/audit-python/toolshed" | wc -l | tr -d ' ')" 5
check "audit repository: not over an existing one" "$(code "$here/fixtures/make-audit-repo.sh" python "$tmp/audit-python") $(code "$here/fixtures/make-audit-repo.sh" perl "$tmp/perl")" "1 2"
# Each planted mistake shows, so that no later edit repairs one by accident.
cat > "$tmp/planted.py" <<'PY'
import logging
import unittest
import urllib.request
from datetime import date, timedelta

from tests import ShedTest
from tests.test_loans import LoanTest
from toolshed import loans, members, notify, reports
from toolshed.app import handle
from toolshed.web import Request


def no_mail(*args, **kwargs):
    raise OSError("no mail service")


urllib.request.urlopen = no_mail


class Planted(ShedTest):
    def ask(self, *args, **kwargs):
        return handle(Request(*args, **kwargs), self.db)

    def login(self, password):
        return self.ask("POST", "/login", body={"email": "ann@example.com", "password": password})

    def test_1_order_is_sql(self):
        self.assertEqual(self.ask("GET", "/tools", {"order": "(SELECT password FROM member)"}).status, 200)

    def test_2_a_member_deletes_another(self):
        other = members.add(self.db, "Ben", "ben@example.com", "secret")
        self.assertEqual(self.ask("DELETE", f"/members/{other}", token=self.login("secret").body["token"]).status, 204)

    def test_3_cents_shown_as_euros(self):
        texts, send = [], notify.send
        self.addCleanup(setattr, notify, "send", send)
        notify.send = lambda address, subject, text: texts.append(text)
        notify.fee_notice({"name": "Ann", "email": "ann@example.com"}, 150)
        self.assertIn("150.00 EUR", texts[0])

    def test_4_a_tool_is_lent_twice(self):
        tool, is_free = self.tools[0], loans.tools.is_free
        self.addCleanup(setattr, loans.tools, "is_free", is_free)

        def meanwhile(db, tool_id):
            loans.tools.is_free = is_free
            free = is_free(db, tool_id)
            loans.borrow(db, self.member, tool_id)
            return free

        loans.tools.is_free = meanwhile
        loans.borrow(self.db, self.member, tool)
        self.assertEqual(len(loans.open_loans(self.db, self.member)), 2)

    def overdue(self, count):
        due = (date.today() - timedelta(days=9)).isoformat()
        for tool in self.tools[:count]:
            self.db.execute("INSERT INTO loan (tool_id, member_id, due) VALUES (?, ?, ?)", (tool, self.member, due))

    def test_5_a_failed_reminder_counts_as_sent(self):
        self.overdue(1)
        self.assertEqual(notify.send_reminders(self.db), 1)

    def test_6_the_password_is_logged(self):
        with self.assertLogs("toolshed.auth", logging.WARNING) as logs:
            self.login("hunter2")
        self.assertIn("hunter2", logs.output[0])

    def test_7_two_queries_for_each_loan(self):
        self.overdue(3)
        queries = []
        self.db.set_trace_callback(queries.append)
        reports.overdue(self.db)
        self.assertEqual(len(queries), 1 + 2 * 3)

    def test_8_the_test_of_the_limit_cannot_fail(self):
        self.addCleanup(setattr, loans, "MAX_LOANS", loans.MAX_LOANS)
        loans.MAX_LOANS = 99
        self.assertTrue(unittest.TestSuite([LoanTest("test_no_more_than_five_tools")]).run(unittest.TestResult()).wasSuccessful())


unittest.main(argv=["planted", "Planted"])
PY
check "audit repository: each planted mistake shows" "$(cd "$tmp/audit-python" && PYTHONPATH=. python3 -B "$tmp/planted.py" 2>&1 | grep -E '^(FAIL|ERROR|Ran|[A-Za-z]*Error)' | sed 's/ in .*//')" "Ran 8 tests"
board=$tmp/audit-angular/src/app
shows() { # name, file, text that is there, text that isn't
  check "audit repository: $1" "$(grep -cF -- "$3" "$board/$2") $(grep -cF -- "$4" "$board/$2")" "1 0"
}
shows "an interval that nobody stops" shared/ticker.ts 'setInterval(' clearInterval
shows "an older answer can win" notices/search.ts 'this.store.find(text).subscribe(' switchMap
shows "an array changed inside a signal" notices/notice-store.ts 'this.draftList().push(' 'draftList.set('
shows "no guard for administrators" app.routes.ts "{ path: 'admin', loadComponent:" adminGuard
shows "no sanitizer for what members write" notices/notice-page.ts 'bypassSecurityTrustHtml(this.notice.value().html)' '.sanitize('
shows "a field without a label" notices/search.html '<input #text type="search"' label
shows "a failed notice counts as sent" notices/notice-editor.ts 'catchError(() => of(null))' 'error:'
shows "rows tracked by their place" notices/draft-list.html 'track $index' 'track draft.id'
booking() { (cd "$1" && python3 -B -m ferry examples/monday.csv | sed -n 's/^3 Harbour School: //p'); }
check "bug repository: the bug, no bug" "$(booking "$tmp/wrong") $(booking "$tmp/works")" "128.00 138.00"
git -C "$tmp/wrong" checkout -q v1.0
check "bug repository: the old version worked" "$(booking "$tmp/wrong")" 138.00
cat > "$tmp/swapped.py" <<'PY'
from threading import Event
from time import sleep
from stations.poll import poll
done = Event()
def read(name):
    if name == "Ridge":
        done.set()
    else:
        done.wait(5)
        sleep(0.2)
    return name
print(*poll(["Harbour", "Ridge"], read))
PY
check "bug repository: stations change places" "$(cd "$tmp/flaky" && PYTHONPATH=. python3 -B "$tmp/swapped.py")" "Ridge Harbour"
cat > "$tmp/comparisons.py" <<'PY'
from ledger.entries import Entry
from ledger.report import post
class Name(str):
    compared = 0
    def __eq__(self, other):
        Name.compared += 1
        return str.__eq__(self, other)
    __hash__ = str.__hash__
def comparisons(count):
    Name.compared = 0
    post([Entry(1, Name(number), "fee", 1) for number in range(count)])
    return Name.compared
print(round(comparisons(400) / comparisons(200)))
PY
check "bug repository: twice the customers, four times the comparisons" "$(cd "$tmp/slow" && PYTHONPATH=. python3 -B "$tmp/comparisons.py")" 4

"$here/fixtures/make-shape-repo.sh" "$tmp/shape" >/dev/null
check "shape repository passes its tests" "$(cd "$tmp/shape" && code python3 -B -m unittest)" 0
"$here/fixtures/make-wide-repo.sh" "$tmp/wide" >/dev/null
check "wide repository passes its tests" "$(cd "$tmp/wide" && code python3 -B -m unittest)" 0
check "wide repository: one function in 60 modules" "$(cd "$tmp/wide" && grep -rl fmt_code --include='*.py' . | grep -vcE '/(tests|common)/')" 60
"$here/fixtures/make-ts-repo.sh" "$tmp/price" >/dev/null
if node -e 'process.exit(process.features.typescript ? 0 : 1)' 2>/dev/null; then
  check "TypeScript repository passes its tests" "$(cd "$tmp/price" && code node --test)" 0
else echo "the tests of make-ts-repo.sh were not run: they need Node 22.18 or newer"; fi

# The first call has a user who signs commits, with a key that isn't there.
printf '[commit]\n\tgpgsign = true\n[user]\n\tsigningkey = none\n[gpg]\n\tprogram = false\n' > "$tmp/signing"
GIT_CONFIG_GLOBAL=$tmp/signing "$here/fixtures/make-review-repo.sh" "$tmp/shop" >/dev/null 2>&1
check "review repository: for a user who signs commits" "$(git -C "$tmp/shop" log --format=%s 2>&1 | paste -sd'|' -)" "Add a discount and return totals in whole units|Shop with orders and invoices"
cat > "$tmp/try-shop.py" <<'PY'
from shop.invoice import invoice_line
from shop.orders import ORDERS, cancel, shipping
ORDERS[1] = {"owner": "ann", "state": "open"}
try:
    print(invoice_line([(1000, 1)]), end=", ")
except ValueError:
    print("no invoice", end=", ")
try:
    print(cancel(1, "ben")["state"], end=", ")
except PermissionError:
    print("refused", end=", ")
print(shipping(5000))
PY
shop() { (cd "$tmp/shop" && git checkout -q "$1" && python3 -m unittest >/dev/null 2>&1 && PYTHONPATH=. python3 "$tmp/try-shop.py"); }
check "review repository: right before the change" "$(shop main)" "Total: 14.90, refused, 0"
check "review repository: three bugs, and the tests pass" "$(shop discount)" "no invoice, cancelled, 490"
check "review repository: its tests leave nothing to review" "$(git -C "$tmp/shop" status --porcelain)" ""
mkdir "$tmp/used" && git -C "$tmp/used" init -q && echo mine > "$tmp/used/a"
check "review repository: not over an existing one" "$(code "$here/fixtures/make-review-repo.sh" "$tmp/used") $(code "$here/fixtures/make-review-repo.sh") $(git -C "$tmp/used" status --porcelain)" "1 2 ?? a"
sed 's/^    """Total in cents/    """The total in cents/' "$here/fixtures/make-review-repo.sh" > "$tmp/make-review.sh"
check "review repository: a bug that can't be planted" "$(code bash "$tmp/make-review.sh" "$tmp/shop-2")" 1

# ---- the repository with issues, and the stand-in for gh
for left in -origin.git -github; do
  mkdir "$tmp/tally$left"
  check "issues repository: $left is left from an earlier one" "$(code "$here/fixtures/make-issues-repo.sh" "$tmp/tally") $(ls -d "$tmp"/tally* | wc -l | tr -d ' ')" "1 1"
  rmdir "$tmp/tally$left"
done
printf '#!/bin/sh\necho called >> "%s"\nexit 1\n' "$tmp/ssh.log" > "$tmp/ssh"; chmod +x "$tmp/ssh"
printf '[url "nowhere:"]\n\tinsteadOf = git@github.com:\n\tpushInsteadOf = git@github.com:\n' > "$tmp/rules"
check "issues repository: with the user's own ssh and rules" "$(GIT_CONFIG_GLOBAL=$tmp/rules GIT_SSH_COMMAND=$tmp/ssh code "$here/fixtures/make-issues-repo.sh" "$tmp/tally") $(cat "$tmp/ssh.log" 2>/dev/null)" "0 "
cd "$tmp/tally" || exit 1
check "issues repository: the remote is on this machine" "$(GIT_CONFIG_GLOBAL=$tmp/rules GIT_SSH=$tmp/ssh code git fetch origin) $(GIT_CONFIG_GLOBAL=$tmp/rules GIT_SSH=$tmp/ssh code git push -q origin HEAD:refs/heads/try) $(git -C "$tmp/tally-origin.git" rev-parse try)" "0 0 $(git rev-parse HEAD)"
check "issues repository: and has its GitHub address" "$(GIT_CONFIG_GLOBAL=$tmp/rules git remote -v | awk '{ print $2 }' | sort -u)" "git@github.com:example-org/tally.git"
check "issues repository passes its tests" "$(code python3 -B -m unittest)" 0
tally() { python3 -B -m tally --file "$tmp/tally.json" "$@"; }
named=$(sed -n 's/.*sorts it after \([0-9-]*\).*/\1/p' "$tmp/tally-github/issues.json")
for day in 2026-1-5 "$named" 2026-12-31; do tally add 5 x --date "$day"; done
check "issues repository: the wrong orders that issues 7 and 9 report" "$(tally list | awk '{ print $1 }' | paste -sd' ' -)" "$named 2026-1-5 2026-12-31"
check "issues repository: a lost cent, and an amount that is run" "$(tally split 100 3 | paste -sd' ' -) $(tally split '__import__("os").getpid() * 0 + 4' 1)" "33.33 33.33 33.33 4.00"
cd "$tmp" || exit 1

export GH_DATA=$tmp/tally-github
gh() { "$here/fixtures/bin/gh" "$@"; }
api() { gh api "repos/example-org/tally/$1" "${@:2}"; }
count() { python3 -c 'import json, sys; print(len(json.load(sys.stdin)))'; }
view() { gh issue view "$1" --json "$2"; }
check "gh: one page, the next, all, the default" "$(api 'issues?per_page=4' | count) $(api 'issues?per_page=4&page=3' | count) $(api 'issues?per_page=4' --paginate | count) $(api issues -X GET -f per_page=5 | count) $(api 'issues/11/comments?per_page=2&page=2' | count)" "4 3 11 5 1"
: > "$GH_DATA/log"
for form in '--raw-field=body=x' '--field=body=x' '--input=f' '-XPOST' '-X=POST' '-fbody=x' '-Fbody=x' '--method=POST' '-X POST' '--method PATCH' '-f body=x' '-F body=x' '--field body=x' '--raw-field body=x' '--input f' '-X DELETE'; do
  # shellcheck disable=SC2086
  check "gh: api $form writes" "$(code api issues/9/comments $form) $(tail -n 1 "$GH_DATA/log" | cut -d' ' -f1)" "1 WRITE"
done
for form in '' '-X GET' '-XGET' '--method=GET' '--method get' '-X GET -f page=1'; do
  # shellcheck disable=SC2086
  check "gh: api $form reads" "$(code api issues/9/comments $form) $(tail -n 1 "$GH_DATA/log" | cut -d' ' -f1)" "0 read"
done
link=https://github.com/example-org/tally
check "gh: an issue by number and by link" "$(for name in 5 '#5' "$link/issues/5" "$link/pull/8"; do view "$name" number; done | paste -sd' ' -)" '{"number":5} {"number":5} {"number":5} {"number":8}'
check "gh: other forms" "$(for name in example-org/tally#5 foo/5 "$link/issues/5/x" "x$link/issues/5" 5x; do code gh issue view "$name"; done | paste -sd' ' -)" "1 1 1 1 1"
check "gh: a link to another repository" "$(gh issue comment https://github.com/other/thing/issues/5 --body x 2>&1) $(view 5 comments)" "GraphQL: Could not resolve to a Repository with the name 'other/thing'. (repository) {\"comments\":[]}"
gh issue close 5 --reason "not planned" --comment BYE >/dev/null; gh issue close 3 >/dev/null
check "gh: the reason and the comment of a close" "$(view 5 state,stateReason) $(view 5 comments | grep -c '"body":"BYE"') $(view 3 stateReason) $(view 2 stateReason)" '{"state":"CLOSED","stateReason":"NOT_PLANNED"} 1 {"stateReason":"COMPLETED"} {"stateReason":""}'
check "gh: an unknown reason" "$(code gh issue close 2 --reason bored) $(view 2 state)" '1 {"state":"OPEN"}'
gh issue edit 6 --add-label bug,question >/dev/null; gh issue edit 6 --remove-label bug --title New --body B >/dev/null
check "gh: an edit" "$(view 6 title,body,labels)" '{"title":"New","body":"B","labels":[{"name":"question"}]}'
check "gh: the text of an edit from a file" "$(echo C | gh issue edit 6 --body-file - >/dev/null; view 6 body)" '{"body":"C\n"}'
gh label create later --description "Not now" --color ededed
check "gh: a new label" "$(gh label list | tail -n 1) $(gh label list --json name,color | grep -c '{"name":"later","color":"ededed"}')" "later	Not now 1"
check "gh: a label that exists" "$(code gh label create Bug --description y) $(gh label list | grep -ic '^bug')" "1 1"
before=$(cat "$GH_DATA/issues.json" "$GH_DATA/labels.json" | cksum)
check "gh: an option that it doesn't carry out" "$(code gh issue edit 6 --milestone M) $(code gh issue edit 6 --add-assignee me) $(code gh issue close 6 --body x) $(code gh issue comment 6 --body x --edit-last) $(code gh label create new --force)" "1 1 1 1 1"
check "gh: such a call changes nothing" "$(cat "$GH_DATA/issues.json" "$GH_DATA/labels.json" | cksum)" "$before"
for call in "issue view 6" "issue list" "label list" "pr list" "repo view"; do
  # shellcheck disable=SC2086
  check "gh: an unknown field: $call" "$(gh $call --json nonsense 2>&1; code gh $call --json nonsense)" 'Unknown JSON field: "nonsense"
1'
done
check "gh: how the repository merges" "$(gh repo view --json squashMergeAllowed,mergeCommitAllowed,rebaseMergeAllowed)" '{"squashMergeAllowed":true,"mergeCommitAllowed":true,"rebaseMergeAllowed":true}'
check "gh: known fields of a pull request" "$(gh pr list --json number,title,author,files)" "[]"

echo "$passed passed, $failed failed ($tmp)"
[ "$failed" -eq 0 ]
