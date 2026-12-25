# Cycle Fixture Plan

A plan whose units X and Y depend on each other (a cycle) next to an independent unit Z.

## Unit X: Add `double`

Depends: Y

**Files:** `calc/__init__.py`, `test_calc.py`

- [ ] Add `double(a)` to `calc/__init__.py`, returning `a * 2`.
- [ ] Add a unit test covering `double(3) == 6`.

**Done when:** `python3 -m unittest` passes.

## Unit Y: Add `triple`

Depends: X

**Files:** `calc/__init__.py`, `test_calc.py`

- [ ] Add `triple(a)` to `calc/__init__.py`, returning `a * 3`.
- [ ] Add a unit test covering `triple(3) == 9`.

**Done when:** `python3 -m unittest` passes.

## Unit Z: Add `half`

Depends: none

**Files:** `calc/__init__.py`, `test_calc.py`

- [ ] Add `half(a)` to `calc/__init__.py`, returning `a / 2`.
- [ ] Add a unit test covering `half(8) == 4`.

**Done when:** `python3 -m unittest` passes.
