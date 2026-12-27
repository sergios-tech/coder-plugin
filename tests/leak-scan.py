#!/usr/bin/env python3
"""Fail when a file or a commit holds something that must not be published.

usage: leak-scan.py [--commits] [--private FILE] [PATH ...]

PATH is a file or folder. The default is every file of this repository that git
does not ignore. --commits also reads every commit: its message, its author and
each line it added; and every tag: its name, its message and who made it.

The scan looks for email addresses, home folders, IP addresses, internal host
names, ids, ticket keys and credentials, and for the names in a private list.
That list is private itself, so it stays outside the repository. It holds one
regular expression per line. Letter case does not matter, and "#" starts a
comment line. After a tab, a line may name the files, separated by spaces, in
which that name is allowed. The message of a commit or a tag is not one of them.

Exit codes: 0 nothing found, 1 something found, 2 the scan was not complete
(no private list, nothing to read), so its result means nothing.
"""
import argparse
import ipaddress
import os
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
PRIVATE = CONFIG / "sergios-tech-plugin/private-words.txt"

DOCUMENTATION_NETS = [ipaddress.ip_network(n) for n in
                      ("127.0.0.0/8", "0.0.0.0/32", "192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24")]
# Standards and placeholders that look like ticket keys.
NOT_TICKETS = {"KEY", "AC", "ADR", "AES", "CVE", "ISO", "RFC", "SHA", "UTF"}
PLACEHOLDER_USERS = {"me", "name", "runner", "user", "you"}


def public_address(match):
    try:
        address = ipaddress.ip_address(match[0])
    except ValueError:
        return True
    return any(address in net for net in DOCUMENTATION_NETS)


# kind, pattern, and a test for the matches that are fine to publish
RULES = [
    ("email address", r"[\w.+-]+@(?:[a-z0-9-]+\.)+[a-z]{2,}",
     lambda m: re.search(r"^git@|[@.](example\.(com|net|org)|example|invalid|test)$", m[0], re.I)),
    ("home folder", r"(?:/home/|/Users/|\\Users\\)([\w.-]+)",
     lambda m: m[1].lower() in PLACEHOLDER_USERS),
    ("IP address", r"(?<![\w.])(?:\d{1,3}\.){3}\d{1,3}(?!\w|\.\d)", public_address),
    ("internal host", r"\b[a-z0-9][a-z0-9.-]*\.(?:internal|intranet|corp|lan|local)(?![\w-]|\.\w)",
     lambda m: m[0].lower() == "host.docker.internal"),
    ("id", r"\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b|\barn:aws:\S*\d{12}|\bprojects/\d+", None),
    ("ticket key", r"(?<![\w-])([A-Z][A-Z0-9]{1,9})-\d+\b", lambda m: m[1].upper() in NOT_TICKETS),
    ("credential",
     r"\bgh[oprsu]_[A-Za-z0-9]{20,}|\bgithub_pat_\w{20,}|\bglpat-[\w-]{20,}|\bxox[abeoprs]-[\w-]{10,}"
     r"|\bAKIA[0-9A-Z]{16}\b|\bAIza[\w-]{35}|\bsk-[\w-]{20,}|\bnpm_[A-Za-z0-9]{36}"
     r"|\beyJ[\w-]{10,}\.eyJ[\w-]{10,}|\bBearer\s+[\w.~+/-]{20,}|://[^\s/:@<>$]+:[^\s/@<>$]+@"
     r"|-----BEGIN [A-Z ]*PRIVATE KEY-----", None),
]
# Only these are exact about upper and lower case.
EXACT = {"ticket key", "credential"}
RULES = [(kind, re.compile(pattern, 0 if kind in EXACT else re.I), fine) for kind, pattern, fine in RULES]


def private_rules(path):
    rules = []
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if line.strip() and not line.startswith("#"):
            name, _, places = line.partition("\t")
            try:
                rules.append(("private name", re.compile(name.strip(), re.I), None, frozenset(places.split())))
            except re.error as error:
                raise ValueError(f"{path}:{number}: {error}") from None
    if not rules:
        raise ValueError(f"{path} holds no names")
    return rules


def leaks(text, rules, name=None):
    """name is the path of the file, from the root of the repository, that holds the text."""
    for kind, pattern, fine, *places in rules:
        if places and name in places[0]:
            continue
        for match in pattern.finditer(text):
            if not (fine and fine(match)):
                # A credential in a log would be a second leak.
                yield kind, match[0][:6] + "..." if kind == "credential" else match[0]


def git(*args):
    return subprocess.run(["git", "-C", REPO, *args], check=True, capture_output=True).stdout


def repository_files():
    names = git("ls-files", "-z", "--cached", "--others", "--exclude-standard").decode().split("\0")
    return [path for name in names if name and (path := REPO / name).is_file()]


def files_under(path):
    if path.is_dir():
        return sorted(p for p in path.rglob("*") if p.is_file() and ".git" not in p.relative_to(path).parts)
    return [path]


def shown(path):
    path = path.resolve()
    return str(path.relative_to(REPO)) if path.is_relative_to(REPO) else path.name


def file_lines(path):
    """Yields (place, text): the path itself, then each line."""
    yield shown(path), shown(path)
    data = path.read_bytes()
    if b"\0" in data:
        print(f"note: {shown(path)} is binary; only its name was read")
        return
    for number, line in enumerate(data.decode(errors="replace").splitlines(), 1):
        yield f"{shown(path)}:{number}", line


def commit_lines():
    """Yields (place, text, is_author, file) for every commit on every branch and tag."""
    log = git("log", "--all", "--patch", "-m", "--root", "--no-color", "--no-ext-diff", "--no-textconv",
              "--format=%x01%h%n%an <%ae>%n%cn <%ce>%n%B%x02").decode(errors="replace")
    for entry in log.split("\x01")[1:]:
        head, _, patch = entry.partition("\x02")
        commit, author, committer, *message = head.split("\n")
        for who in {author, committer}:
            yield f"commit {commit} author", who, True, None
        for line in message:
            yield f"commit {commit} message", line, False, None
        name = ""
        for line in patch.split("\n"):
            if line.startswith("+++ "):
                name = line[4:].removeprefix("b/")
                yield f"commit {commit} {name}", name, False, name
            elif line.startswith("+"):
                yield f"commit {commit} {name}", line[1:], False, name


def tag_lines():
    """Yields (place, text, is_author, file) for every tag. Only an annotated tag has a message and a tagger."""
    fields = git("for-each-ref", "refs/tags", "--format=%(objecttype)%00%(refname:short)%00%(taggername) %(taggeremail)"
                 "%00%(contents:subject)%0a%(contents:body)%00").decode(errors="replace").split("\0")
    for kind, name, tagger, message in zip(*[iter(fields)] * 4):
        yield f"tag {name}", name, False, None
        if kind.strip() == "tag":  # for another one, git gives the message of the commit
            yield f"tag {name} author", tagger, True, None
            for line in message.splitlines():
                yield f"tag {name} message", line, False, None


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="*", type=Path, metavar="PATH")
    parser.add_argument("--commits", action="store_true", help="also read every commit and tag")
    parser.add_argument("--private", type=Path, default=PRIVATE, metavar="FILE",
                        help=f"private names (default: {PRIVATE.name} in the user's settings folder)")
    args = parser.parse_args()

    problems, names = [], []
    try:
        names = private_rules(args.private)
    except (OSError, ValueError) as error:
        problems.append(f"private list: {error}")
    rules = RULES + names

    files = [f for p in args.paths for f in files_under(p)] if args.paths else repository_files()
    problems += [f"not found: {f}" for f in files if not f.is_file()]
    files = [f for f in files if f.is_file()]
    if not files:
        problems.append("no files to read")

    found = {}
    for path in files:
        for place, text in file_lines(path):
            for kind, what in leaks(text, rules, shown(path)):
                found.setdefault((place, kind, what))
    commits = 0
    if args.commits:
        commits = int(git("rev-list", "--all", "--count"))
        for place, text, is_author, name in [*commit_lines(), *tag_lines()]:
            # The author's address is public by choice; a private name in it is not.
            for kind, what in leaks(text, names if is_author else rules, name):
                found.setdefault((place, kind, what))

    for place, kind, what in found:
        print(f"LEAK {place}: {kind}: {what}")
    for problem in problems:
        print(f"ERROR {problem}", file=sys.stderr)
    read = f"{len(files)} files" + (f" and {commits} commits" if args.commits else "")
    print(f"{read} read: {len(found)} leaks")
    return 2 if problems else 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
