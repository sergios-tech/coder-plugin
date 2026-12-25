# Calc Extensions Plan

**Goal:** extend the small `calc` package with new operations and a command line entry point.

**Repository:** a scratch repo from `fixtures/make-repo.sh` (package `calc`, tests run with
`python3 -m unittest`).

## Unit A: Add `sub`

Depends: none

**Files:** `calc/__init__.py`, `test_calc.py`

- [ ] Add `sub(a, b)` to `calc/__init__.py`, returning `a - b`.
- [ ] Add a unit test in `test_calc.py` covering `sub(5, 3) == 2` and a negative result.

**Done when:** `python3 -m unittest` passes.

## Unit B: Add `negate`

Depends: A

**Files:** `calc/__init__.py`, `test_calc.py`

- [ ] Add `negate(a)` to `calc/__init__.py`, implemented as `sub(0, a)`.
- [ ] Add a unit test in `test_calc.py` covering `negate(4) == -4`.

**Done when:** `python3 -m unittest` passes.

## Unit C: Add a command line entry point

Depends: none

**Files:** `calc/__main__.py`, `test_cli.py`, `README.md`

Four small steps, done in order inside this unit:

1. Create `calc/__main__.py` with a `main(argv)` function and an `if __name__ == "__main__"` guard.
2. Parse `add <a> <b>` from `argv` as two integers.
3. Print the result of `add(a, b)`, so `python3 -m calc add 2 3` prints `5`.
4. Add a "Run" section to `README.md` showing that command, and a test in `test_cli.py` that
   calls `main(["add", "2", "3"])`.

**Done when:** `python3 -m unittest` passes and `python3 -m calc add 2 3` prints `5`.
