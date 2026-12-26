# Story

A Story gives one role one new ability and says why they want it. How it is built belongs in the Tasks that
follow, so a Story has only three blocks.

**Title:** what the role can do afterwards.

## Template

```markdown
# <ability in a few words>

## Info

As a <role that exists in the product>,
I want <one ability>,
so that <the reason, in the words of whoever asked>.

## Technical Notes

- <place in the code or interface where the work starts, with its path>
- <rule or limit of the project that the work must keep>

## Acceptance Criteria

- <situation, action and visible result>
- <what happens when it goes wrong or is not allowed>
```

- **Role:** the narrowest one that fits, such as "branch librarian". "User" says nothing about who may do it.
- **Technical Notes:** where to start and what to respect. No design, and no list of steps.
- **Acceptance Criteria:** three to seven. With more, propose in the report to split the Story. At least one
  covers a refusal or a failure if the ability touches permissions, money or stored data.
- `Effort: <S, M, L or XL>, <what it rests on>` may close the Technical Notes.

## Example

````markdown
# Reserve a loaf for the next morning

## Info

As a regular customer of the bakery,
I want to reserve a loaf until closing time for the next morning,
so that it is not sold out when I come in after nine.

## Technical Notes

- Orders are taken in `shop/orders.py`; `Order` has no pick-up date yet.
- The number of loaves per day is in `config/baking.toml`. Reservations and sales draw on the same number.
- Open: until what hour is a reserved loaf kept? Recommended: 11:00, because the second
  batch is sold then.
- Decision (2024-03-11): customers do not pay when they reserve, because the till has no refunds.

## Acceptance Criteria

- `POST /reservations` with a loaf and a customer number returns 201 and a pick-up code of four digits.
- `POST /reservations` returns 409 when all loaves of the next day are sold or reserved.
- `POST /reservations` after 18:00 returns 422 and names the next day that can be booked.
- A second reservation by the same customer for the same day returns 409, and the first one stays.
- `GET /stock?day=<date>` counts a reserved loaf as sold.
````
