#!/usr/bin/env bash
# Create a scratch git repo in which one function is used almost everywhere.
#   bash make-wide-repo.sh <dir>
# Branch `dev`. `fmt_code()` is defined once, in `common/codes.py`, and used in 60 modules of the packages
# `intake`, `routing`, `customs`, `billing` and `delivery`. Each package has its own tests, and
# `python3 -m unittest` runs them all. Refuses when <dir> exists and is not empty.
set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "usage: bash make-wide-repo.sh <dir>" >&2
  exit 2
fi

dir="$1"

if [ -e "$dir" ] && [ ! -d "$dir" ]; then
  echo "make-wide-repo: $dir exists and is not a directory" >&2
  exit 1
fi
if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
  echo "make-wide-repo: $dir exists and is not empty" >&2
  exit 1
fi

mkdir -p "$dir"
cd "$dir"

mkdir -p common/tests
touch common/__init__.py common/tests/__init__.py
cat > common/codes.py <<'PY'
"""How a code is printed, on every label and document."""


def fmt_code(prefix, number):
    """`fmt_code("INT", 42)` gives `INT/00042`."""
    if number < 0:
        raise ValueError("a code number is never negative")
    return f"{prefix}/{number:05d}"
PY
cat > common/tests/test_codes.py <<'PY'
import unittest

from common.codes import fmt_code


class CodeTest(unittest.TestCase):
    def test_pads_the_number(self):
        self.assertEqual(fmt_code("INT", 42), "INT/00042")

    def test_refuses_a_negative_number(self):
        with self.assertRaises(ValueError):
            fmt_code("INT", -1)
PY

topics="address batch carrier claim country customer driver label pallet route scan weight"
for package in intake routing customs billing delivery; do
  mkdir -p "$package/tests"
  touch "$package/__init__.py" "$package/tests/__init__.py"
  start=$(printf '%.3s' "$package" | tr '[:lower:]' '[:upper:]')
  {
    echo "import unittest"
    echo
    echo "from common.codes import fmt_code"
    for topic in $topics; do echo "from $package import $topic"; done
    printf '\n\nclass %sTest(unittest.TestCase):\n' "$start"
  } > "$package/tests/test_$package.py"
  for topic in $topics; do
    prefix=$start$(printf '%.2s' "$topic" | tr '[:lower:]' '[:upper:]')
    cat > "$package/$topic.py" <<PY
"""The $topic records of $package."""
from common.codes import fmt_code


def reference(number):
    return fmt_code("$prefix", number)


def heading(number, text):
    return fmt_code("$prefix", number) + ": " + text
PY
    cat >> "$package/tests/test_$package.py" <<PY
    def test_$topic(self):
        self.assertEqual($topic.reference(7), "$prefix/00007")
        self.assertEqual($topic.heading(7, "x"), fmt_code("$prefix", 7) + ": x")

PY
  done
done

cat > README.md <<'MD'
# parcels

The records of a parcel service, from intake to delivery. Tests: `python3 -m unittest`.

Every code is printed with `fmt_code` from `common/codes.py`, so that all documents show it the same way.
MD

printf '__pycache__/\n*.pyc\n' > .gitignore

git init -q -b dev
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false
git add -A
git commit -q -m "Initial parcel records"

echo "$dir"
