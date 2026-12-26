# Bug

A Bug is one defect: what happens, what should happen, and how to see the difference.

**Title:** the symptom, the place and the condition: "Loan list shows a returned book after a time change".

## Template

```markdown
# <symptom, place and condition>

## Info

<What is wrong, for whom, and what it costs them. Two to four sentences.>

## Environment

- **Version:** <branch and commit, or release>
- **Where:** <system, runtime and client in which it was seen>
- **Data:** <account, role or records that the steps need, or "none">

## Steps to Reproduce

1. <starting point: role and page, or folder>
2. <one action>

## Expected Result

<One outcome, and what says so: a document, a test or a person.>

## Actual Result

<One outcome. The exact message or status in a code block.>

## Technical Details

- **Root cause:** <wrong assumption in the code, with path and line, or "Not yet known.">
- **Fix:** <what to change; leave it out while the cause is unknown>
- **Also affected:** <what else uses this code>

## Acceptance Criteria

- The steps to reproduce give <the expected result>.
- <boundary next to the failing case, with its value> gives <the result>.
- <behaviour that must stay as it is>

## Scope

- <the repair and its test>

## Out of Scope

- <related defect or clean-up that stays, with its ticket, if there is one>

## Authorization

- <the operation>: <role or policy by its name in the code>

## Tests

**Unit:**

- <test file or class>: <the failing input from the steps>

**Manual:**

- <what is run again by hand>

## Summary

<The defect in one sentence, the repair in another.>

- Effort: <S, M, L or XL>, <what it rests on>
- Severity: <critical, high, medium or low>, <what it rests on>
```

- **Steps to Reproduce:** numbered, one action each, and written as they were run.
- **Expected** and **Actual Result** each hold one outcome and don't explain it. Causes go in Technical Details.
- **Root cause** comes first there. A guess is not a cause: write "Not yet known." and what has been ruled out.
- **Acceptance Criteria:** the first one is always that the steps now give the expected result.
- **Tests:** one of them uses the input that fails today.
- **Severity** says how much harm it does. How soon it is repaired is somebody else's decision.

## Example

````markdown
# Price list rounds 0.125 down when a pastry is sold by weight

## Info

`pricelist` prints a price that is one cent too low when the exact amount ends in half a cent. Customers who
compare the list with the receipt see two prices, because the till rounds up. It affects goods sold by weight.

## Environment

- **Version:** `main` at `4f2c9ab`
- **Where:** Python 3.12 on Linux, on the command line
- **Data:** none

## Steps to Reproduce

1. Go to the root of the repository.
2. Run `python3 -m bakery.pricelist --item almond --grams 50 --per-kilo 2.50`.

## Expected Result

The price is `0.13`. `docs/prices.md` says: "Half a cent is rounded up, as on the till."

## Actual Result

The price is one cent lower, and the command exits 0:

```
almond  50 g  0.12
```

## Technical Details

- **Root cause:** `format_price()` calls `round(amount, 2)` on a float (`bakery/pricelist.py:27`). Python rounds a
  half to the even digit, so 0.125 becomes 0.12.
- **Fix:** calculate with `Decimal` and `ROUND_HALF_UP`, as `till/receipt.py:14` does.
- **Also affected:** `bakery/labels.py:40` prints shelf labels with the same function.
- To verify: labels that were printed earlier show the lower price. Compare one from the shop with its receipt.

## Acceptance Criteria

- The steps to reproduce print `almond  50 g  0.13`.
- An amount of 0.124 is printed as `0.12`, and 0.126 as `0.13`.
- An amount without a fraction of a cent, such as 2.50, is printed as before.

## Scope

- `format_price()` and its tests

## Out of Scope

- Printing the shelf labels again

## Authorization

Not applicable.

## Tests

**Unit:**

- `tests/test_pricelist.py`: 0.125, 0.124, 0.126 and 2.50

**Manual:**

- Run the steps again and compare the price with a receipt from the till.

## Summary

The price list rounds half a cent to the even digit, while the till rounds it up. Using the till's rounding in
`format_price()` makes both show the same price.

- Effort: S, one function that two programs call
- Severity: medium, wrong prices are shown but not charged
````
