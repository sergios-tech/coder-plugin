#!/usr/bin/env bash
# Create a scratch git repo for the fixtures in this folder.
#   bash make-repo.sh <dir>
# Branch `dev`, package `calc` with add(), and a passing `python3 -m unittest`.
# Refuses when <dir> exists and is not empty.
set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "usage: bash make-repo.sh <dir>" >&2
  exit 2
fi

dir="$1"

if [ -e "$dir" ] && [ ! -d "$dir" ]; then
  echo "make-repo: $dir exists and is not a directory" >&2
  exit 1
fi
if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
  echo "make-repo: $dir exists and is not empty" >&2
  exit 1
fi

mkdir -p "$dir"
cd "$dir"

mkdir calc
cat > calc/__init__.py <<'PY'
"""A tiny calculator package used as a scratch fixture."""


def add(a, b):
    return a + b
PY

cat > test_calc.py <<'PY'
import unittest

from calc import add


class AddTest(unittest.TestCase):
    def test_add(self):
        self.assertEqual(add(2, 3), 5)

    def test_add_negative(self):
        self.assertEqual(add(-1, 1), 0)


if __name__ == "__main__":
    unittest.main()
PY

cat > README.md <<'MD'
# calc

A tiny calculator package. Tests: `python3 -m unittest`.
MD

printf '__pycache__/\n*.pyc\n' > .gitignore

git init -q -b dev
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false
git add -A
git commit -q -m "Initial calc package"

echo "$dir"
