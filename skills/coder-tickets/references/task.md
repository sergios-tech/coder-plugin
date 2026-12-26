# Task

A Task is one piece of engineering work with a result that can be checked.

**Title:** a verb first, then the component: "Move the loan rules into `rules.py`".

## Template

```markdown
# <verb and component>

## Info

<What changes, in which component, and why. Two to five sentences.>

## Technical Details

- **<Topic in a word or two>:** <how it is today, with path and line, or a rule that the work must keep>
- **Interface:** <signature, route or format that changes, and who uses it today>
- To verify: <claim without evidence>. <The check that settles it.>

## Acceptance Criteria

- <method and route, or command> returns <status or result> when <the condition>
- <method and route, or command> returns <status or result> when <error or limit>

## Scope

- <what is delivered, documents included>

## Out of Scope

- <what a reader may expect and will not get, with the ticket that covers it, if there is one>

## Authorization

- <the operation>: <role or policy by its name in the code>, <what others get>

## Tests

**Unit:**

- <test file or class>: <cases it has to cover>

**Integration:**

- <what is checked across parts>

## Summary

<The result and the largest risk or dependency. Two or three sentences that do not repeat the Info.>

- Effort: <S, M, L or XL>, <what it rests on>
```

- **Info** says what and why, not when the work is done; that is for the criteria.
- **Technical Details:** one topic for each item. Begin a limit that stays with `Known limit:`.
- **Authorization** names every operation that the Task adds or changes. If all signed-in people may use it,
  say so. If someone sees less instead of being refused, say what they see.
- **Tests:** drop a kind that does not apply, and add `**Manual:**` for a check by hand.

## Example

````markdown
# Refuse a renewal while another reader waits for the book

## Info

`renew()` in `library/loans.py` extends every loan by 21 days, even when another reader has reserved the book.
The branch librarians asked for this change because reserved books come back up to six weeks late. It concerns
the renewal at the desk and the one in the reader's account, which share the function.

## Technical Details

- **Today:** `renew()` (`library/loans.py:88`) checks only the number of renewals. It never reads `reservations`.
- **Waiting readers:** `Reservations.waiting(book_id)` (`library/reservations.py:31`) already returns them in
  order.
- **Interface:** `renew()` raises `LoanError` for each refusal. Both callers show its text, so they stay as they
  are (`desk/views.py:120`, `account/views.py:64`).
- Decision (2024-04-02): a librarian can't override the refusal, because the waiting reader was promised the book.
- Known limit: a reservation that arrives after the renewal does not shorten the loan.
- To verify: the nightly import renews loans through the same function. Read the import job, which is in another
  repository.

## Acceptance Criteria

- `POST /loans/{id}/renewal` returns 409 with the text `reserved by another reader` when someone waits for the
  book, and the due date stays.
- `POST /loans/{id}/renewal` returns 200 and a due date 21 days later when nobody waits.
- A reader's own reservation of the same book does not block their renewal.
- The third renewal of a loan returns 409 with the text `renewed too often`, as it does today.

## Scope

- The check in `renew()` and its message
- The section "Renewing" in `docs/loans.md`

## Out of Scope

- Telling the waiting reader when the book will be back
- Changing the 21 days

## Authorization

- `POST /loans/{id}/renewal`: the reader who has the loan, or the role `librarian`. Others get 403, as today.

## Tests

**Unit:**

- `tests/test_loans.py`: someone waits, nobody waits, only the reader's own reservation

**Integration:**

- `tests/test_account_api.py`: status and text of the refusal, and the due date read back afterwards

## Summary

A reserved book can no longer be kept by renewing it. The nightly import is the largest risk: if it uses
`renew()`, its loans are refused too, and it has to handle that.

- Effort: S, one condition in one function and three tests
````
