# Fixture task list

- [ ] 1. Add `sub` to the calc package
  - Files: modify `calc/__init__.py`, `test_calc.py`
  - Interfaces — produces: `calc.sub(a, b)` returning `a - b`.
  - Done when: `python3 -m unittest` passes with a new test for `sub(5, 3) == 2`.

- [ ] 2. Add `mul` to the calc package
  - Files: modify `calc/__init__.py`, `test_calc.py`
  - Interfaces — produces: `calc.mul(a, b)` returning `a * b`.
  - Done when: `python3 -m unittest` passes with a new test for `mul(2, 3) == 6`.

- [ ] 3. Add `negate` to the calc package
  - Depends: 1
  - Files: modify `calc/__init__.py`, `test_calc.py`
  - Interfaces — consumes: `calc.sub` from item 1. Produces: `calc.negate(a)` implemented as `sub(0, a)`.
  - Done when: `python3 -m unittest` passes with a new test for `negate(4) == -4`.
