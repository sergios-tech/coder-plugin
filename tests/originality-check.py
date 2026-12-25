#!/usr/bin/env python3
"""Fail when one of our files shares a run of words with text by someone else.

usage: originality-check.py [--words N] [--sources FILE] [--allow FILE] [PATH ...]

PATH is a file or folder to check. The default is every file of this repository
that git does not ignore, apart from LICENSE, whose text is a standard one.
Import lines in Python files are left out too.

--sources names a file with one folder per line: the skill packs and other
third-party text on this machine to compare with. It differs per machine, so it
stays outside the repository. --allow names the phrases a person has reviewed.

It finds copied wording, not a paraphrase.

Exit codes: 0 nothing copied, 1 shared runs found, 2 the check was not complete
(a source is missing or has no text), so its result means nothing.
"""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
SOURCES = CONFIG / "sergios-tech-plugin/third-party.txt"

THIRD_PARTY_TYPES = {".md", ".txt", ".sh", ".py", ".mjs"}
# The last one is where installed copies of our own plugins live.
SKIP_DIRS = {".git", "node_modules", "__pycache__", "sergios-tech"}
WORD = re.compile(r"[a-z0-9]+")
# Two programs that need the same modules have not copied from each other.
IMPORT = re.compile(r"\s*(import [\w.]+|from [\w.]+ import )")


def lines_of(path):
    """The lines of a settings file, without comments and empty lines."""
    return [line.strip() for line in path.read_text().splitlines()
            if line.strip() and not line.startswith("#")]


def files_under(path):
    if path.is_file():
        return [path]
    return sorted(p for p in path.rglob("*")
                  if p.is_file() and not SKIP_DIRS & set(p.relative_to(path).parts))


def repository_files():
    names = subprocess.run(["git", "-C", REPO, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                           check=True, capture_output=True).stdout.decode().split("\0")
    return [path for name in names if name and (path := REPO / name).is_file() and name != "LICENSE"]


def words_of(text):
    return WORD.findall(text.lower())


def runs(words, n):
    return (" ".join(words[i:i + n]) for i in range(len(words) - n + 1))


def words_with_lines(path):
    code = path.suffix == ".py"
    return [(word, number) for number, line in enumerate(path.read_text(errors="replace").split("\n"), 1)
            if not (code and IMPORT.match(line)) for word in words_of(line)]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("paths", nargs="*", type=Path, metavar="PATH")
    parser.add_argument("--words", type=int, default=12, help="shortest run that fails (default 12)")
    parser.add_argument("--sources", type=Path, default=SOURCES, metavar="FILE",
                        help=f"folders to compare with (default: {SOURCES.name} in the user's settings folder)")
    parser.add_argument("--allow", type=Path, default=HERE / "originality-allow.txt", metavar="FILE",
                        help="reviewed phrases, one per line (default: beside this script)")
    args = parser.parse_args()
    n = args.words
    if n < 1:
        parser.error("--words must be at least 1")

    problems = []
    ours = {}
    for path in args.paths or [REPO]:
        files = files_under(path) if args.paths else repository_files()
        found = {f.resolve(): words_with_lines(f) for f in files}
        if not any(found.values()):
            problems.append(f"nothing to check in {path}")
        ours.update(found)

    third = set()
    try:
        roots = [Path(line).expanduser() for line in lines_of(args.sources)]
        if not roots:
            problems.append(f"{args.sources} names no folders")
    except OSError as error:
        roots = []
        problems.append(f"list of sources: {error}")
    for root in roots:
        found = [p.resolve() for p in files_under(root) if p.suffix in THIRD_PARTY_TYPES]
        if not found:
            problems.append(f"no third-party text in {root}")
        third.update(found)
    third -= ours.keys()

    allowed = set()
    try:
        for line in lines_of(args.allow):
            allowed.update(runs(words_of(line), n))
    except OSError as error:
        problems.append(f"allow list: {error}")

    wanted = {run for words in ours.values() for run in runs([w for w, _ in words], n)} - allowed
    source = {}
    for path in sorted(third):
        for run in runs(words_of(path.read_text(errors="replace")), n):
            if run in wanted:
                source.setdefault(run, path)

    copied = 0
    for path, words in ours.items():
        text = [w for w, _ in words]
        hits = [i for i, run in enumerate(runs(text, n)) if run in source]
        while hits:
            # Join overlapping hits into one passage.
            size = 1
            while size < len(hits) and hits[size] == hits[size - 1] + 1:
                size += 1
            first, last = hits[0], hits[size - 1] + n
            print(f"COPIED {path}:{words[first][1]} ({last - first} words)\n"
                  f"  text: {' '.join(text[first:last])}\n"
                  f"  also in: {source[' '.join(text[first:first + n])]}")
            copied += 1
            hits = hits[size:]

    for problem in problems:
        print(f"ERROR {problem}", file=sys.stderr)
    print(f"{len(ours)} files checked against {len(third)} third-party files: "
          f"{copied} shared passages of {n} or more words")
    return 2 if problems else 1 if copied else 0


if __name__ == "__main__":
    sys.exit(main())
