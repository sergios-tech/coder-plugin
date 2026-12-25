# Spec: `calc` command line interface

## Purpose

Let a user run the `calc` package from a shell: `python3 -m calc <operation> <a> <b>`.

## Behaviour

- Operations: `add`, `sub`. Both take two integers and print the integer result on one line.
- `python3 -m calc add 2 3` prints `5`; `python3 -m calc sub 5 3` prints `2`.
- An unknown operation prints `unknown operation: <name>` to stderr and exits with status 2.
- Missing or non-integer arguments print a one-line usage message to stderr and exit with status 2.
- Exit status is 0 on success.

## Constraints

- Standard library only; Python 3.
- Keep the arithmetic in `calc/__init__.py`; the CLI lives in `calc/__main__.py` and only parses
  arguments and prints.
- Existing tests keep passing; run them with `python3 -m unittest`.

## Acceptance

1. `python3 -m calc add 2 3` prints `5` and exits 0.
2. `python3 -m calc sub 5 3` prints `2` and exits 0.
3. `python3 -m calc mul 2 3` exits 2 and prints `unknown operation: mul` to stderr.
4. `python3 -m calc add 2` exits 2 with a usage message.
5. Unit tests cover the cases above, including the exit statuses.

## Documentation

`README.md` gets a "Run" section showing the two example commands.
