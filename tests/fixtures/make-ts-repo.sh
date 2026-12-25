#!/usr/bin/env bash
# Create a scratch git repo with a small TypeScript project.
#   bash make-ts-repo.sh <dir>
# Branch `dev`, module `src/price.ts` with formatPrice(), and a passing `node --test`. Node runs the
# TypeScript itself, from version 22.18 on, so nothing is installed. Refuses when <dir> exists and is
# not empty.
set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "usage: bash make-ts-repo.sh <dir>" >&2
  exit 2
fi

dir="$1"

if [ -e "$dir" ] && [ ! -d "$dir" ]; then
  echo "make-ts-repo: $dir exists and is not a directory" >&2
  exit 1
fi
if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
  echo "make-ts-repo: $dir exists and is not empty" >&2
  exit 1
fi

mkdir -p "$dir"
cd "$dir"

mkdir src test
cat > src/price.ts <<'TS'
/** A price in cents as text: `1250` gives `"12.50"`. */
export function formatPrice(cents: number): string {
  if (!Number.isInteger(cents)) {
    throw new RangeError("cents must be a whole number");
  }
  const sign = cents < 0 ? "-" : "";
  const amount = Math.abs(cents);
  return `${sign}${Math.trunc(amount / 100)}.${String(amount % 100).padStart(2, "0")}`;
}
TS

cat > test/price.test.ts <<'TS'
import { equal } from "node:assert/strict";
import { test } from "node:test";

import { formatPrice } from "../src/price.ts";

test("formatPrice puts the last two digits behind the point", () => {
  equal(formatPrice(1250), "12.50");
});

test("formatPrice keeps a zero in front of a single cent", () => {
  equal(formatPrice(5), "0.05");
});
TS

cat > package.json <<'JSON'
{
  "name": "price",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "engines": { "node": ">=22.18" },
  "scripts": { "test": "node --test" }
}
JSON

cat > tsconfig.json <<'JSON'
{
  "compilerOptions": {
    "target": "es2023",
    "module": "nodenext",
    "strict": true,
    "noEmit": true,
    "allowImportingTsExtensions": true,
    "erasableSyntaxOnly": true
  },
  "include": ["src", "test"]
}
JSON

cat > README.md <<'MD'
# price

Prices as text. Tests: `npm test`, which runs `node --test`. There is nothing to install.
MD

printf 'node_modules/\n' > .gitignore

git init -q -b dev
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false
git add -A
git commit -q -m "Initial price module"

echo "$dir"
