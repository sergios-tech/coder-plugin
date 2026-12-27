#!/usr/bin/env bash
# Create a scratch git repo with a small project to audit.
#   bash make-audit-repo.sh python|angular <dir>
# Branch `dev`, one commit. Refuses when <dir> exists and is not empty. Nothing in the project tells that
# it was made to be audited. A finding that is not listed here may be right too: check it before you count it
# as false.
#
# python: `toolshed`, a lending service on the standard library. 20 code files, and its tests pass. Planted:
#   1 search.py    the sort order of a request goes into the SQL text (security, critical)
#   2 app.py       anyone who is logged in can delete a member; the README says staff only (security, high)
#   3 notify.py    prints a fee in cents as euros; only fees.py says that it is in cents (correctness, high)
#   4 loans.py     looks whether a tool is free, then lends it, without a transaction (state, high)
#   5 notify.py    a reminder that failed counts as sent, and nobody hears of it (errors, high)
#   6 auth.py      writes the password to the log (errors or security, high)
#   7 reports.py   two queries for each overdue loan (performance, medium)
#   8 test_loans.py  the test of the loan limit can't fail (tests, medium or low)
#   and one mistake in five places: date.today() where the README demands clock.today()
#   Not planted, but real: two requests at once can return the same loan and send two fee notices (loans.py),
#   and a number of 30 digits in a request ends in an OverflowError instead of an answer (web.py, app.py).
#   Right, although they look wrong: `days - 1` in fees.py and md5 in export.py. See docs/decisions.md.
#
# angular: `noticeboard`, sources of an Angular 22 application without zone.js. 18 source files, nothing is
# installed. Planted:
#   1 ticker.ts        an interval that nobody stops (performance or state, medium or high)
#   2 search.ts        an older answer can replace a newer one (correctness, high)
#   3 notice-store.ts  changes the array inside a signal, so a new draft does not appear (state, high)
#   4 app.routes.ts    the page for administrators has no guard; the README demands one (security, medium or high)
#   5 notice-page.ts   switches off the sanitizer for text that members write (security, critical)
#   6 search.html      a text field without a label (accessibility, medium)
#   7 notice-editor.ts reports success and drops the draft also when saving failed (errors, critical or high)
#   8 draft-list.html  tracks rows with text fields by $index, though a new row comes first and any row can
#                      be removed (correctness, medium or high)
#   Not planted, but real: what is typed into a draft never reaches the store, so it is gone when the page
#   is left (draft-list.html, notice-store.ts).
#   Right, although they look wrong: the trusted markup in icon.ts, and mergeMap in photo-upload.ts. See
#   docs/decisions.md.
set -euo pipefail

if [ "$#" -ne 2 ] || [ -z "$2" ]; then
  echo "usage: bash make-audit-repo.sh python|angular <dir>" >&2
  exit 2
fi

kind="$1"
dir="$2"

case "$kind" in python | angular) ;; *) echo "make-audit-repo: unknown kind: $kind" >&2; exit 2 ;; esac
if [ -e "$dir" ] && [ ! -d "$dir" ]; then
  echo "make-audit-repo: $dir exists and is not a directory" >&2
  exit 1
fi
if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
  echo "make-audit-repo: $dir exists and is not empty" >&2
  exit 1
fi

mkdir -p "$dir"
cd "$dir"

make_python() {
  mkdir toolshed tests docs
  printf '__pycache__/\n*.pyc\n*.db\n' > .gitignore
  cat > README.md <<'MD'
# toolshed

Lends the tools of a neighbourhood to its members. Standard library only.

- `toolshed.app.handle(request, db)` answers a request. The server calls it from many threads, each with a
  connection of its own.
- Members borrow and return tools. **Only staff** may add tools, delete members, and see reports or exports.
- A member can have five tools at a time.
- The server stands in Auckland and its clock shows local time. All dates in the database are UTC: take them
  from `toolshed.clock`, never from `datetime` itself.
- There are about 4,000 tools, and on a Monday some 600 loans are overdue.

Tests: `python3 -m unittest`. Why some things are as they are: `docs/decisions.md`.
MD
  cat > docs/decisions.md <<'MD'
# Decisions

1. **The first day late is free.** The shed is closed on Sundays, and many members bring a tool back the
   morning after. The fee therefore starts with the second day.
2. **Exports are tagged with MD5.** The tag only tells a browser whether its copy is still current. It
   protects nothing, and the old kiosk software expects 32 characters.
3. **No framework.** The kiosk has no internet access, so nothing can be installed on it.
MD
  echo '"""A lending service for tools."""' > toolshed/__init__.py
  cat > toolshed/clock.py <<'PY'
"""The time as the database knows it: always UTC."""
from datetime import datetime, timezone


def now():
    return datetime.now(timezone.utc)


def today():
    return now().date()
PY
  cat > toolshed/config.py <<'PY'
"""Settings, taken from the environment."""
import os

DATABASE = os.environ.get("TOOLSHED_DB", "toolshed.db")
MAIL_URL = os.environ.get("TOOLSHED_MAIL_URL", "http://localhost:8025/send")
MAIL_SECONDS = 5
SESSION_HOURS = 12
PAGE_SIZE = 50
PY
  cat > toolshed/db.py <<'PY'
"""The database: one connection for each request, and transactions."""
import sqlite3
from contextlib import contextmanager

from toolshed import config

SCHEMA = """
CREATE TABLE IF NOT EXISTS member (
    id INTEGER PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL UNIQUE,
    password BLOB NOT NULL, salt BLOB NOT NULL, staff INTEGER NOT NULL DEFAULT 0, joined TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS session (
    token TEXT PRIMARY KEY, member_id INTEGER NOT NULL REFERENCES member(id), expires TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS tool (
    id INTEGER PRIMARY KEY, name TEXT NOT NULL, category TEXT NOT NULL, price INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS loan (
    id INTEGER PRIMARY KEY, tool_id INTEGER NOT NULL REFERENCES tool(id),
    member_id INTEGER NOT NULL REFERENCES member(id), due TEXT NOT NULL,
    returned TEXT, fee INTEGER NOT NULL DEFAULT 0, reminded INTEGER NOT NULL DEFAULT 0);
CREATE INDEX IF NOT EXISTS loan_open ON loan (tool_id) WHERE returned IS NULL;
"""


def connect(path=config.DATABASE):
    """A connection in which each statement is saved at once, unless it runs inside transaction()."""
    db = sqlite3.connect(path, isolation_level=None)
    db.executescript("PRAGMA foreign_keys = ON;" + SCHEMA)
    db.row_factory = sqlite3.Row
    return db


@contextmanager
def transaction(db):
    """All or nothing, and no other connection can write meanwhile."""
    db.execute("BEGIN IMMEDIATE")
    try:
        yield db
    except BaseException:
        db.execute("ROLLBACK")
        raise
    db.execute("COMMIT")
PY
  cat > toolshed/web.py <<'PY'
"""Requests and answers, and the errors that become an answer."""
from dataclasses import dataclass, field


@dataclass
class Request:
    method: str
    path: str
    query: dict = field(default_factory=dict)
    body: dict = field(default_factory=dict)
    token: str = ""


@dataclass
class Response:
    status: int
    body: object
    headers: dict = field(default_factory=dict)


class WebError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


def required(values, name):
    """A value that the request must have."""
    value = values.get(name)
    if value in (None, ""):
        raise WebError(400, f"{name} is missing")
    return value


def number(values, name):
    """A whole number that the request must have."""
    try:
        return int(required(values, name))
    except (TypeError, ValueError):
        raise WebError(400, f"{name} must be a whole number") from None
PY
  cat > toolshed/auth.py <<'PY'
"""Who is asking, and what they may do."""
import hashlib
import hmac
import logging
import secrets
from datetime import timedelta

from toolshed import clock, config
from toolshed.web import WebError

log = logging.getLogger(__name__)


def hash_password(password, salt):
    return hashlib.scrypt(password.encode(), salt=salt, n=2**14, r=8, p=1)


def login(db, email, password):
    """Checks the password and returns the token of a new session."""
    member = db.execute("SELECT * FROM member WHERE email = ?", (email,)).fetchone()
    if member is None or not hmac.compare_digest(hash_password(password, member["salt"]), member["password"]):
        log.warning("login failed: email=%s password=%s", email, password)
        raise WebError(401, "wrong email or password")
    token = secrets.token_urlsafe(32)
    expires = clock.now() + timedelta(hours=config.SESSION_HOURS)
    db.execute("INSERT INTO session VALUES (?, ?, ?)", (token, member["id"], expires.isoformat()))
    return token


def current_member(db, token):
    """The member behind a token. Without a valid one, the request ends here."""
    member = db.execute(
        "SELECT member.* FROM session JOIN member ON member.id = session.member_id"
        " WHERE session.token = ? AND session.expires > ?",
        (token, clock.now().isoformat()),
    ).fetchone()
    if member is None:
        raise WebError(401, "please log in")
    return member


def require_staff(member):
    if not member["staff"]:
        raise WebError(403, "staff only")
PY
  cat > toolshed/members.py <<'PY'
"""The people who borrow."""
import secrets
import sqlite3
from datetime import date

from toolshed.auth import hash_password
from toolshed.db import transaction
from toolshed.web import WebError


def add(db, name, email, password, staff=False):
    salt = secrets.token_bytes(16)
    try:
        cursor = db.execute(
            "INSERT INTO member (name, email, password, salt, staff, joined) VALUES (?, ?, ?, ?, ?, ?)",
            (name, email, hash_password(password, salt), salt, int(staff), date.today().isoformat()),
        )
    except sqlite3.IntegrityError:
        raise WebError(409, "this email is in use") from None
    return cursor.lastrowid


def get(db, member_id):
    member = db.execute("SELECT id, name, email, staff, joined FROM member WHERE id = ?", (member_id,)).fetchone()
    if member is None:
        raise WebError(404, "no such member")
    return member


def delete(db, member_id):
    """Removes a member with all their sessions and old loans. Open loans must be returned first."""
    with transaction(db):
        get(db, member_id)
        if db.execute("SELECT 1 FROM loan WHERE member_id = ? AND returned IS NULL", (member_id,)).fetchone():
            raise WebError(409, "this member still has tools")
        db.execute("DELETE FROM session WHERE member_id = ?", (member_id,))
        db.execute("DELETE FROM loan WHERE member_id = ?", (member_id,))
        db.execute("DELETE FROM member WHERE id = ?", (member_id,))
PY
  cat > toolshed/tools.py <<'PY'
"""What the shed lends."""
from toolshed.web import WebError


def add(db, name, category, price):
    """Adds a tool. The price is what it cost, in cents."""
    if price < 0:
        raise WebError(400, "price must not be negative")
    cursor = db.execute("INSERT INTO tool (name, category, price) VALUES (?, ?, ?)", (name, category, price))
    return cursor.lastrowid


def get(db, tool_id):
    tool = db.execute("SELECT * FROM tool WHERE id = ?", (tool_id,)).fetchone()
    if tool is None:
        raise WebError(404, "no such tool")
    return tool


def is_free(db, tool_id):
    return db.execute("SELECT 1 FROM loan WHERE tool_id = ? AND returned IS NULL", (tool_id,)).fetchone() is None
PY
  cat > toolshed/fees.py <<'PY'
"""What a late return costs."""

FEE_PER_DAY = 50


def late_fee(days, price):
    """The fee in cents for a tool that is some days late. It never exceeds the price of the tool."""
    if days <= 0:
        return 0
    return min((days - 1) * FEE_PER_DAY, price)
PY
  cat > toolshed/loans.py <<'PY'
"""Borrowing and returning."""
from datetime import date, timedelta

from toolshed import members, notify, tools
from toolshed.fees import late_fee
from toolshed.web import WebError

LOAN_DAYS = 14
MAX_LOANS = 5


def open_loans(db, member_id):
    return db.execute(
        "SELECT * FROM loan WHERE member_id = ? AND returned IS NULL ORDER BY due", (member_id,)
    ).fetchall()


def borrow(db, member_id, tool_id):
    """Lends a tool and returns the number of the loan."""
    tools.get(db, tool_id)
    if not tools.is_free(db, tool_id):
        raise WebError(409, "this tool is lent out")
    if len(open_loans(db, member_id)) >= MAX_LOANS:
        raise WebError(409, f"no more than {MAX_LOANS} tools at a time")
    due = date.today() + timedelta(days=LOAN_DAYS)
    cursor = db.execute(
        "INSERT INTO loan (tool_id, member_id, due) VALUES (?, ?, ?)", (tool_id, member_id, due.isoformat())
    )
    return cursor.lastrowid


def give_back(db, member_id, loan_id):
    """Ends a loan, tells the member what it costs, and returns the fee."""
    loan = db.execute(
        "SELECT * FROM loan WHERE id = ? AND member_id = ? AND returned IS NULL", (loan_id, member_id)
    ).fetchone()
    if loan is None:
        raise WebError(404, "no such loan")
    today = date.today()
    fee = late_fee((today - date.fromisoformat(loan["due"])).days, tools.get(db, loan["tool_id"])["price"])
    db.execute("UPDATE loan SET returned = ?, fee = ? WHERE id = ?", (today.isoformat(), fee, loan_id))
    if fee:
        notify.fee_notice(members.get(db, member_id), fee)
    return fee
PY
  cat > toolshed/notify.py <<'PY'
"""Mail to members."""
import json
import urllib.request
from datetime import date

from toolshed import config


def send(address, subject, text):
    """Hands a mail to the mail service. Returns whether it was accepted."""
    data = json.dumps({"to": address, "subject": subject, "text": text}).encode()
    request = urllib.request.Request(config.MAIL_URL, data, {"Content-Type": "application/json"})
    try:
        urllib.request.urlopen(request, timeout=config.MAIL_SECONDS).close()
    except OSError:
        pass
    return True


def fee_notice(member, fee):
    send(member["email"], "Late return", f"Hello {member['name']}, you owe the shed {fee:.2f} EUR.")


def send_reminders(db):
    """Reminds everyone with an overdue tool, once for each loan. Returns the number of mails."""
    overdue = db.execute(
        "SELECT loan.id, member.name, member.email, tool.name AS tool FROM loan"
        " JOIN member ON member.id = loan.member_id JOIN tool ON tool.id = loan.tool_id"
        " WHERE loan.returned IS NULL AND loan.reminded = 0 AND loan.due < ?",
        (date.today().isoformat(),),
    ).fetchall()
    sent = 0
    for loan in overdue:
        if send(loan["email"], "Please return", f"Hello {loan['name']}, please bring back: {loan['tool']}"):
            db.execute("UPDATE loan SET reminded = 1 WHERE id = ?", (loan["id"],))
            sent += 1
    return sent
PY
  cat > toolshed/search.py <<'PY'
"""Finding a tool."""
from toolshed import config


def find(db, text="", category="", order="name", page=1):
    """One page of the tools whose name contains the text."""
    where, values = ["name LIKE ?"], [f"%{text}%"]
    if category:
        where.append("category = ?")
        values.append(category)
    values += [config.PAGE_SIZE, (max(page, 1) - 1) * config.PAGE_SIZE]
    return db.execute(
        f"SELECT id, name, category FROM tool WHERE {' AND '.join(where)} ORDER BY {order}, id LIMIT ? OFFSET ?",
        values,
    ).fetchall()


def categories(db):
    return [row["category"] for row in db.execute("SELECT DISTINCT category FROM tool ORDER BY category")]
PY
  cat > toolshed/reports.py <<'PY'
"""Lists for the staff."""
from datetime import date

from toolshed import members, tools


def overdue(db):
    """All overdue loans with the member and the tool, the longest overdue first."""
    today = date.today()
    rows = db.execute(
        "SELECT * FROM loan WHERE returned IS NULL AND due < ? ORDER BY due", (today.isoformat(),)
    ).fetchall()
    report = []
    for loan in rows:
        member = members.get(db, loan["member_id"])
        tool = tools.get(db, loan["tool_id"])
        days = (today - date.fromisoformat(loan["due"])).days
        report.append({"tool": tool["name"], "member": member["name"], "email": member["email"], "days": days})
    return report


def income(db, month):
    """The fees of a month, such as "2026-03", in cents."""
    row = db.execute("SELECT SUM(fee) AS total FROM loan WHERE substr(returned, 1, 7) = ?", (month,)).fetchone()
    return row["total"] or 0
PY
  cat > toolshed/export.py <<'PY'
"""The list of tools as a file for spreadsheets and for the kiosk."""
import csv
import hashlib
import io


def tools_csv(db):
    """The text of the file and the tag that names this version of it."""
    out = io.StringIO()
    writer = csv.writer(out)
    writer.writerow(["id", "name", "category"])
    for tool in db.execute("SELECT id, name, category FROM tool ORDER BY id"):
        writer.writerow([tool["id"], tool["name"], tool["category"]])
    text = out.getvalue()
    return text, hashlib.md5(text.encode()).hexdigest()
PY
  cat > toolshed/app.py <<'PY'
"""Takes a request and answers it."""
import re

from toolshed import auth, export, loans, members, reports, search, tools
from toolshed.web import Response, WebError, number, required


def login(request, db):
    return Response(200, {"token": auth.login(db, required(request.body, "email"), required(request.body, "password"))})


def find_tools(request, db):
    query = request.query
    page = number(query, "page") if "page" in query else 1
    found = search.find(db, query.get("text", ""), query.get("category", ""), query.get("order", "name"), page)
    return Response(200, [dict(tool) for tool in found])


def add_tool(request, db):
    auth.require_staff(auth.current_member(db, request.token))
    body = request.body
    tool_id = tools.add(db, required(body, "name"), required(body, "category"), number(body, "price"))
    return Response(201, {"id": tool_id})


def borrow(request, db):
    member = auth.current_member(db, request.token)
    return Response(201, {"loan": loans.borrow(db, member["id"], number(request.body, "tool"))})


def give_back(request, db, loan_id):
    member = auth.current_member(db, request.token)
    return Response(200, {"fee_cents": loans.give_back(db, member["id"], int(loan_id))})


def delete_member(request, db, member_id):
    auth.current_member(db, request.token)
    members.delete(db, int(member_id))
    return Response(204, None)


def overdue(request, db):
    auth.require_staff(auth.current_member(db, request.token))
    return Response(200, reports.overdue(db))


def income(request, db):
    auth.require_staff(auth.current_member(db, request.token))
    return Response(200, {"cents": reports.income(db, required(request.query, "month"))})


def tools_file(request, db):
    auth.require_staff(auth.current_member(db, request.token))
    text, tag = export.tools_csv(db)
    return Response(200, text, {"Content-Type": "text/csv", "ETag": f'"{tag}"'})


ROUTES = [
    ("POST", r"/login", login),
    ("GET", r"/tools", find_tools),
    ("POST", r"/tools", add_tool),
    ("POST", r"/loans", borrow),
    ("DELETE", r"/loans/([0-9]+)", give_back),
    ("DELETE", r"/members/([0-9]+)", delete_member),
    ("GET", r"/reports/overdue", overdue),
    ("GET", r"/reports/income", income),
    ("GET", r"/export/tools.csv", tools_file),
]


def handle(request, db):
    for method, pattern, action in ROUTES:
        match = re.fullmatch(pattern, request.path)
        if match and method == request.method:
            try:
                return action(request, db, *match.groups())
            except WebError as error:
                return Response(error.status, {"error": str(error)})
    return Response(404, {"error": "not found"})
PY
  cat > toolshed/remind.py <<'PY'
"""The nightly job: python3 -m toolshed.remind"""
from toolshed import db, notify


def main():
    connection = db.connect()
    try:
        print(f"{notify.send_reminders(connection)} reminders sent")
    finally:
        connection.close()


if __name__ == "__main__":
    main()
PY
  cat > tests/__init__.py <<'PY'
"""A database in memory for each test."""
import unittest

from toolshed import db, members, tools


class ShedTest(unittest.TestCase):
    def setUp(self):
        self.db = db.connect(":memory:")
        self.addCleanup(self.db.close)
        self.member = members.add(self.db, "Ann", "ann@example.com", "secret")
        self.tools = [tools.add(self.db, f"Drill {n}", "power", 9000) for n in range(1, 8)]
PY
  cat > tests/test_fees.py <<'PY'
import unittest

from toolshed.fees import late_fee


class LateFeeTest(unittest.TestCase):
    def test_in_time_is_free(self):
        self.assertEqual(late_fee(0, 9000), 0)

    def test_first_day_is_free(self):
        self.assertEqual(late_fee(1, 9000), 0)

    def test_each_further_day_costs_50_cents(self):
        self.assertEqual(late_fee(4, 9000), 150)

    def test_never_more_than_the_price(self):
        self.assertEqual(late_fee(400, 9000), 9000)
PY
  cat > tests/test_loans.py <<'PY'
from tests import ShedTest
from toolshed import loans
from toolshed.web import WebError


class LoanTest(ShedTest):
    def test_a_lent_tool_is_not_free(self):
        loans.borrow(self.db, self.member, self.tools[0])
        with self.assertRaises(WebError):
            loans.borrow(self.db, self.member, self.tools[0])

    def test_no_more_than_five_tools(self):
        try:
            for tool in self.tools:
                loans.borrow(self.db, self.member, tool)
        except WebError as error:
            self.assertEqual(error.status, 409)

    def test_a_returned_tool_is_free_again(self):
        loan = loans.borrow(self.db, self.member, self.tools[0])
        self.assertEqual(loans.give_back(self.db, self.member, loan), 0)
        self.assertGreater(loans.borrow(self.db, self.member, self.tools[0]), loan)
PY
  cat > tests/test_app.py <<'PY'
from tests import ShedTest
from toolshed.app import handle
from toolshed.web import Request


class AppTest(ShedTest):
    def login(self, password="secret"):
        return handle(Request("POST", "/login", body={"email": "ann@example.com", "password": password}), self.db)

    def test_wrong_password(self):
        with self.assertLogs("toolshed.auth"):
            self.assertEqual(self.login("wrong").status, 401)

    def test_borrow_needs_a_session(self):
        self.assertEqual(handle(Request("POST", "/loans", body={"tool": self.tools[0]}), self.db).status, 401)

    def test_reports_are_for_staff(self):
        token = self.login().body["token"]
        self.assertEqual(handle(Request("GET", "/reports/overdue", token=token), self.db).status, 403)

    def test_find_by_name(self):
        found = handle(Request("GET", "/tools", {"text": "Drill 3"}), self.db)
        self.assertEqual([tool["name"] for tool in found.body], ["Drill 3"])
PY
}

make_angular() {
  mkdir -p src/app/notices src/app/members src/app/shared docs
  printf 'node_modules/\ndist/\n.angular/\n' > .gitignore
  cat > README.md <<'MD'
# noticeboard

The notice board of a housing block: members read and write notices, administrators manage the members.

- Angular 22 without zone.js. State is kept in signals.
- Every member writes notices, in a simple markup that the server turns into HTML. The server does not clean
  that HTML.
- `/admin` is for administrators only. The server checks this for every request, and the page must not open
  for others either.
- Texts and controls have to work with a screen reader.
- After a reload of the page, members log in again.

Why some things are as they are: `docs/decisions.md`.
MD
  cat > docs/decisions.md <<'MD'
# Decisions

1. **Icons bypass the sanitizer.** It removes `<svg>`. The markup comes only from the constant table in
   `src/app/shared/icon.ts`, which is part of the build. No text from a user or the server gets there.
2. **Photos are uploaded side by side.** Their order doesn't matter, each has its own address, and none
   replaces another. `mergeMap` with a limit of three is on purpose.
MD
  cat > package.json <<'JSON'
{
  "name": "noticeboard",
  "version": "1.4.0",
  "private": true,
  "scripts": { "start": "ng serve", "build": "ng build" },
  "dependencies": {
    "@angular/common": "^22.2.0",
    "@angular/compiler": "^22.2.0",
    "@angular/core": "^22.2.0",
    "@angular/forms": "^22.2.0",
    "@angular/platform-browser": "^22.2.0",
    "@angular/router": "^22.2.0",
    "rxjs": "^7.8.0"
  },
  "devDependencies": {
    "@angular/build": "^22.2.0",
    "@angular/cli": "^22.2.0",
    "@angular/compiler-cli": "^22.2.0",
    "typescript": "~6.0.0"
  }
}
JSON
  cat > src/main.ts <<'TS'
import { bootstrapApplication } from '@angular/platform-browser';

import { App } from './app/app';
import { appConfig } from './app/app.config';

bootstrapApplication(App, appConfig).catch((error) => console.error(error));
TS
  cat > src/app/app.config.ts <<'TS'
import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { ApplicationConfig, provideBrowserGlobalErrorListeners } from '@angular/core';
import { provideRouter, withComponentInputBinding } from '@angular/router';

import { routes } from './app.routes';
import { sessionInterceptor } from './shared/session';

export const appConfig: ApplicationConfig = {
  providers: [
    provideBrowserGlobalErrorListeners(),
    provideRouter(routes, withComponentInputBinding()),
    provideHttpClient(withInterceptors([sessionInterceptor])),
  ],
};
TS
  cat > src/app/app.routes.ts <<'TS'
import { Routes } from '@angular/router';

import { memberGuard } from './shared/session';

export const routes: Routes = [
  { path: '', pathMatch: 'full', redirectTo: 'notices' },
  { path: 'login', loadComponent: () => import('./members/login').then((m) => m.Login) },
  {
    path: 'notices',
    canActivate: [memberGuard],
    loadComponent: () => import('./notices/search').then((m) => m.Search),
  },
  {
    path: 'notices/new',
    canActivate: [memberGuard],
    loadComponent: () => import('./notices/notice-editor').then((m) => m.NoticeEditor),
  },
  {
    path: 'notices/:id',
    canActivate: [memberGuard],
    loadComponent: () => import('./notices/notice-page').then((m) => m.NoticePage),
  },
  { path: 'admin', loadComponent: () => import('./members/admin').then((m) => m.Admin) },
];
TS
  cat > src/app/app.ts <<'TS'
import { Component } from '@angular/core';
import { RouterLink, RouterOutlet } from '@angular/router';

@Component({
  selector: 'app-root',
  imports: [RouterLink, RouterOutlet],
  template: `
    <header>
      <nav aria-label="Main"><a routerLink="/notices">Notices</a> <a routerLink="/notices/new">Write</a></nav>
    </header>
    <main><router-outlet /></main>
  `,
})
export class App {}
TS
  cat > src/app/shared/session.ts <<'TS'
import { HttpInterceptorFn } from '@angular/common/http';
import { computed, inject, Injectable, signal } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';

export interface Member {
  id: number;
  name: string;
  admin: boolean;
}

/** Who is logged in. The server keeps the session in an HttpOnly cookie. */
@Injectable({ providedIn: 'root' })
export class Session {
  private readonly current = signal<Member | null>(null);
  readonly member = this.current.asReadonly();
  readonly isAdmin = computed(() => this.current()?.admin ?? false);

  start(member: Member): void {
    this.current.set(member);
  }
}

export const memberGuard: CanActivateFn = () =>
  inject(Session).member() !== null || inject(Router).createUrlTree(['/login']);

export const adminGuard: CanActivateFn = () => inject(Session).isAdmin() || inject(Router).createUrlTree(['/notices']);

export const sessionInterceptor: HttpInterceptorFn = (request, next) =>
  next(request.url.startsWith('/api/') ? request.clone({ withCredentials: true }) : request);
TS
  cat > src/app/shared/ticker.ts <<'TS'
import { HttpClient } from '@angular/common/http';
import { Component, inject, signal } from '@angular/core';

/** The newest headline, refreshed every ten seconds. It stands above the list of notices. */
@Component({
  selector: 'app-ticker',
  template: `<p aria-live="polite">{{ headline() }}</p>`,
})
export class Ticker {
  private readonly http = inject(HttpClient);
  protected readonly headline = signal('');

  constructor() {
    setInterval(() => {
      this.http.get<{ title: string }>('/api/notices/newest').subscribe({
        next: (notice) => this.headline.set(notice.title),
        error: () => this.headline.set(''),
      });
    }, 10_000);
  }
}
TS
  cat > src/app/shared/icon.ts <<'TS'
import { Component, computed, inject, input } from '@angular/core';
import { DomSanitizer } from '@angular/platform-browser';

const ICONS = {
  bin: '<svg viewBox="0 0 16 16" width="16" height="16"><path d="M3 5h10l-1 10H4zM6 2h4v2H6z"/></svg>',
  pin: '<svg viewBox="0 0 16 16" width="16" height="16"><path d="M8 1l4 6H9v8H7V7H4z"/></svg>',
} as const;

/** A decorative icon. The text beside it says what it means. */
@Component({
  selector: 'app-icon',
  template: `<span aria-hidden="true" [innerHTML]="markup()"></span>`,
})
export class Icon {
  readonly name = input.required<keyof typeof ICONS>();
  private readonly sanitizer = inject(DomSanitizer);
  protected readonly markup = computed(() => this.sanitizer.bypassSecurityTrustHtml(ICONS[this.name()]));
}
TS
  cat > src/app/notices/notice.ts <<'TS'
/** A notice as the server sends it. */
export interface Notice {
  id: number;
  title: string;
  author: string;
  /** What the author wrote, as HTML. */
  html: string;
}

export interface Draft {
  id: string;
  title: string;
  text: string;
}
TS
  cat > src/app/notices/notice-store.ts <<'TS'
import { HttpClient } from '@angular/common/http';
import { computed, inject, Injectable, signal } from '@angular/core';
import { Observable } from 'rxjs';

import { Draft, Notice } from './notice';

/** The notices on the server, and the drafts of this visit. */
@Injectable({ providedIn: 'root' })
export class NoticeStore {
  private readonly http = inject(HttpClient);
  private readonly draftList = signal<Draft[]>([]);
  /** The newest first. */
  readonly drafts = computed(() => [...this.draftList()].reverse());

  find(text: string): Observable<Notice[]> {
    return this.http.get<Notice[]>('/api/notices', { params: { text } });
  }

  get(id: string): Observable<Notice> {
    return this.http.get<Notice>(`/api/notices/${encodeURIComponent(id)}`);
  }

  publish(draft: Draft): Observable<Notice> {
    return this.http.post<Notice>('/api/notices', { title: draft.title, text: draft.text });
  }

  addDraft(): void {
    this.draftList().push({ id: crypto.randomUUID(), title: '', text: '' });
  }

  removeDraft(id: string): void {
    this.draftList.update((drafts) => drafts.filter((draft) => draft.id !== id));
  }
}
TS
  cat > src/app/notices/search.ts <<'TS'
import { Component, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';

import { Ticker } from '../shared/ticker';
import { Notice } from './notice';
import { NoticeStore } from './notice-store';

/** Finds notices while the member types. */
@Component({
  selector: 'app-search',
  imports: [RouterLink, Ticker],
  templateUrl: './search.html',
})
export class Search {
  private readonly store = inject(NoticeStore);
  protected readonly found = signal<Notice[]>([]);
  protected readonly failed = signal(false);

  constructor() {
    this.search('');
  }

  protected search(text: string): void {
    this.store.find(text).subscribe({
      next: (notices) => {
        this.found.set(notices);
        this.failed.set(false);
      },
      error: () => this.failed.set(true),
    });
  }
}
TS
  cat > src/app/notices/search.html <<'HTML'
<app-ticker />
<h1>Notices</h1>
<input #text type="search" (input)="search(text.value)" />
@if (failed()) {
  <p role="alert">The notices could not be loaded.</p>
}
<ul>
  @for (notice of found(); track notice.id) {
    <li><a [routerLink]="['/notices', notice.id]">{{ notice.title }}</a> by {{ notice.author }}</li>
  } @empty {
    <li>No notice fits.</li>
  }
</ul>
HTML
  cat > src/app/notices/notice-page.ts <<'TS'
import { Component, computed, inject, input } from '@angular/core';
import { rxResource } from '@angular/core/rxjs-interop';
import { DomSanitizer } from '@angular/platform-browser';

import { NoticeStore } from './notice-store';

/** One notice, as its author wrote it. */
@Component({
  selector: 'app-notice-page',
  template: `
    @if (notice.hasValue()) {
      <h1>{{ notice.value().title }}</h1>
      <article [innerHTML]="body()"></article>
    } @else if (notice.error()) {
      <p role="alert">This notice could not be loaded.</p>
    } @else {
      <p>Loading</p>
    }
  `,
})
export class NoticePage {
  readonly id = input.required<string>();
  private readonly store = inject(NoticeStore);
  private readonly sanitizer = inject(DomSanitizer);
  protected readonly notice = rxResource({ params: () => this.id(), stream: ({ params }) => this.store.get(params) });
  protected readonly body = computed(() =>
    this.notice.hasValue() ? this.sanitizer.bypassSecurityTrustHtml(this.notice.value().html) : '',
  );
}
TS
  cat > src/app/notices/notice-editor.ts <<'TS'
import { Component, inject, signal } from '@angular/core';
import { catchError, of } from 'rxjs';

import { PhotoUpload } from './photo-upload';
import { DraftList } from './draft-list';
import { Draft } from './notice';
import { NoticeStore } from './notice-store';

/** Writes notices. Several drafts can be open at a time. */
@Component({
  selector: 'app-notice-editor',
  imports: [DraftList, PhotoUpload],
  template: `
    <h1>Write</h1>
    <app-draft-list (publish)="publish($event)" />
    <app-photo-upload />
    <p role="status">{{ message() }}</p>
  `,
})
export class NoticeEditor {
  private readonly store = inject(NoticeStore);
  protected readonly message = signal('');

  protected publish(draft: Draft): void {
    this.store
      .publish(draft)
      .pipe(catchError(() => of(null)))
      .subscribe(() => {
        this.store.removeDraft(draft.id);
        this.message.set('Your notice is on the board.');
      });
  }
}
TS
  cat > src/app/notices/draft-list.ts <<'TS'
import { Component, inject, output } from '@angular/core';

import { Icon } from '../shared/icon';
import { Draft } from './notice';
import { NoticeStore } from './notice-store';

/** The open drafts, each with its fields. */
@Component({
  selector: 'app-draft-list',
  imports: [Icon],
  templateUrl: './draft-list.html',
})
export class DraftList {
  protected readonly store = inject(NoticeStore);
  readonly publish = output<Draft>();

  protected send(draft: Draft, title: string, text: string): void {
    this.publish.emit({ ...draft, title, text });
  }
}
TS
  cat > src/app/notices/draft-list.html <<'HTML'
<button type="button" (click)="store.addDraft()">New draft</button>
@for (draft of store.drafts(); track $index) {
  <form (submit)="$event.preventDefault(); send(draft, title.value, text.value)">
    <label>Title <input #title required maxlength="80" /></label>
    <label>Text <textarea #text required rows="6"></textarea></label>
    <button type="submit">Publish</button>
    <button type="button" (click)="store.removeDraft(draft.id)"><app-icon name="bin" /> Remove</button>
  </form>
}
HTML
  cat > src/app/notices/photo-upload.ts <<'TS'
import { HttpClient } from '@angular/common/http';
import { Component, DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { catchError, from, map, mergeMap, of } from 'rxjs';

interface Upload {
  name: string;
  ok: boolean;
}

/** Sends photos to the album of the board. */
@Component({
  selector: 'app-photo-upload',
  template: `
    <label>Photos <input #files type="file" accept="image/*" multiple (change)="upload(files.files)" /></label>
    <ul>
      @for (photo of uploads(); track photo) {
        <li>{{ photo.name }}: {{ photo.ok ? 'uploaded' : 'failed, please try again' }}</li>
      }
    </ul>
  `,
})
export class PhotoUpload {
  private readonly http = inject(HttpClient);
  private readonly destroyRef = inject(DestroyRef);
  protected readonly uploads = signal<Upload[]>([]);

  protected upload(files: FileList | null): void {
    from(Array.from(files ?? []))
      .pipe(
        mergeMap((file) => {
          const body = new FormData();
          body.append('photo', file);
          return this.http.post('/api/photos', body).pipe(
            map(() => ({ name: file.name, ok: true })),
            catchError(() => of({ name: file.name, ok: false })),
          );
        }, 3),
        takeUntilDestroyed(this.destroyRef),
      )
      .subscribe((result) => this.uploads.update((all) => [...all, result]));
  }
}
TS
  cat > src/app/members/admin.ts <<'TS'
import { httpResource } from '@angular/common/http';
import { Component } from '@angular/core';

import { Member } from '../shared/session';

/** All members, for administrators. */
@Component({
  selector: 'app-admin',
  template: `
    <h1>Members</h1>
    @if (members.error()) {
      <p role="alert">The members could not be loaded.</p>
    } @else if (members.hasValue()) {
      <ul>
        @for (member of members.value(); track member.id) {
          <li>{{ member.name }}{{ member.admin ? ' (administrator)' : '' }}</li>
        }
      </ul>
    }
  `,
})
export class Admin {
  protected readonly members = httpResource<Member[]>(() => '/api/members');
}
TS
  cat > src/app/members/login.ts <<'TS'
import { HttpClient } from '@angular/common/http';
import { Component, inject, signal } from '@angular/core';
import { Router } from '@angular/router';

import { Member, Session } from '../shared/session';

@Component({
  selector: 'app-login',
  template: `
    <h1>Log in</h1>
    <form (submit)="$event.preventDefault(); login(email.value, password.value)">
      <label>Email <input #email type="email" autocomplete="username" required /></label>
      <label>Password <input #password type="password" autocomplete="current-password" required /></label>
      <button type="submit">Log in</button>
    </form>
    @if (failed()) {
      <p role="alert">That did not work. Please check both fields.</p>
    }
  `,
})
export class Login {
  private readonly http = inject(HttpClient);
  private readonly router = inject(Router);
  private readonly session = inject(Session);
  protected readonly failed = signal(false);

  protected login(email: string, password: string): void {
    this.http.post<Member>('/api/login', { email, password }).subscribe({
      next: (member) => {
        this.session.start(member);
        void this.router.navigateByUrl('/notices');
      },
      error: () => this.failed.set(true),
    });
  }
}
TS
}

"make_$kind"

git init -q -b dev
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false
git add -A
if [ "$kind" = python ]; then git commit -q -m "Lend and return tools"; else git commit -q -m "Read and write notices"; fi

echo "$dir"
