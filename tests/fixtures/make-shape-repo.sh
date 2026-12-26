#!/usr/bin/env bash
# Create a scratch git repo whose history shows one badly placed idea and three things that are fine.
#   bash make-shape-repo.sh <dir>
# Branch `dev`, 27 commits, package `shop`, and a passing `python3 -m unittest`:
#   - How a price is rounded and shown is written out in five files of five folders. Five commits changed three
#     to five of them for one reason, and two repairs followed for a file that had been forgotten.
#   - `shop/tax/rates.py` changes just as often, but alone: a law changes, and only this module knows the rates.
#   - `shop/customers/names.py` and `shop/catalogue/numbers.py` look alike and change for different reasons.
#   - `shop/stock/gateway.py` only passes calls on. A decision record says why.
# The history also holds a move, a commit that only formats, and a lock file.
# Refuses when <dir> exists and is not empty.
set -euo pipefail

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "usage: bash make-shape-repo.sh <dir>" >&2
  exit 2
fi

dir="$1"

if [ -e "$dir" ] && [ ! -d "$dir" ]; then
  echo "make-shape-repo: $dir exists and is not a directory" >&2
  exit 1
fi
if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
  echo "make-shape-repo: $dir exists and is not empty" >&2
  exit 1
fi

mkdir -p "$dir"
cd "$dir"

git init -q -b dev
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false

commits=0
save() { # message; one commit every two weeks, always with the same dates
  local when
  when="$((1736150400 + commits * 1209600)) +0000"
  commits=$((commits + 1))
  git add -A
  GIT_AUTHOR_DATE=$when GIT_COMMITTER_DATE=$when git commit -q -m "$1"
}
swap() { # file, old text, new text; the old text has to be there
  local text
  text=$(OLD=$2 NEW=$3 awk '
    { all = all $0 "\n" }
    END {
      at = index(all, ENVIRON["OLD"])
      if (!at) exit 1
      printf "%s%s%s", substr(all, 1, at - 1), ENVIRON["NEW"], substr(all, at + length(ENVIRON["OLD"]))
    }' "$1") || { echo "make-shape-repo: not in $1: $2" >&2; exit 1; }
  printf '%s\n' "$text" > "$1"
}

# ---- the shop grows
mkdir -p shop/cart shop/tax shop/invoices shop/mail shop/api shop/customers shop/catalogue shop/stock tests docs/decisions
touch shop/__init__.py tests/__init__.py
for package in cart tax invoices mail api customers catalogue stock; do touch "shop/$package/__init__.py"; done
printf '__pycache__/\n*.pyc\n' > .gitignore
printf 'tzdata==2025.1\n' > requirements.lock
cat > README.md <<'MD'
# shop

The back end of a small tea shop. Tests: `python3 -m unittest`. Decisions are in `docs/decisions/`.
MD
cat > shop/cart/totals.py <<'PY'
"""The line that a customer sees under the cart."""
from decimal import Decimal


def total_line(items, currency):
    """`items` are pairs of a price and a count."""
    total = sum((price * count for price, count in items), Decimal(0))
    return f'Total: {currency} {total:.2f}'
PY
cat > tests/test_cart.py <<'PY'
import unittest
from decimal import Decimal

from shop.cart.totals import total_line


class CartTest(unittest.TestCase):
    def test_total(self):
        self.assertEqual(total_line([(Decimal("2.50"), 3)], "EUR"), "Total: EUR 7.50")


if __name__ == "__main__":
    unittest.main()
PY
save "Start the shop with a cart"

cat > shop/tax/rates.py <<'PY'
"""Which tax rate holds for an article on a day.

Callers name the kind of article and the day. The rates and their dates are known only here.
"""
from datetime import date
from decimal import Decimal

_RATES = {
    'standard': [
        (date(2007, 1, 1), '19'),
    ],
    'food': [
        (date(1983, 7, 1), '7'),
    ],
}


def tax_rate(kind, day):
    """The rate in per cent. An unknown kind is a KeyError, a day before the first rate a ValueError."""
    rate = None
    for start, value in _RATES[kind]:
        if start <= day:
            rate = value
    if rate is None:
        raise ValueError(f'no {kind} rate on {day}')
    return Decimal(rate)
PY
cat > tests/test_tax.py <<'PY'
import unittest
from datetime import date
from decimal import Decimal

from shop.tax.rates import tax_rate


class TaxTest(unittest.TestCase):
    def test_standard(self):
        self.assertEqual(tax_rate("standard", date(2019, 5, 1)), Decimal("19"))

    def test_before_the_first_rate(self):
        with self.assertRaises(ValueError):
            tax_rate("standard", date(1960, 1, 1))
PY
save "Look up the tax rate of an article"

cat > shop/invoices/text.py <<'PY'
"""The text of an invoice."""
from decimal import Decimal


def _shown(price, currency):
    return f'{currency} {price:.2f}'


def invoice_text(number, lines, currency):
    """`lines` are pairs of a title and a price."""
    text = [f'Invoice {number}']
    due = Decimal(0)
    for title, price in lines:
        text.append(f'{title}: {_shown(price, currency)}')
        due += price
    text.append(f'To pay: {_shown(due, currency)}')
    return '\n'.join(text)
PY
cat > tests/test_invoices.py <<'PY'
import unittest
from decimal import Decimal

from shop.invoices.text import invoice_text


class InvoiceTest(unittest.TestCase):
    def test_lines_and_sum(self):
        text = invoice_text(7, [("Assam", Decimal("4.20")), ("Sencha", Decimal("6.30"))], "EUR")
        self.assertEqual(text, "Invoice 7\nAssam: EUR 4.20\nSencha: EUR 6.30\nTo pay: EUR 10.50")
PY
save "Write invoices"

cat > shop/mail/receipt.py <<'PY'
"""The mail that confirms a payment."""


def receipt(name, paid, currency):
    return f'Dear {name},\nwe received {currency} {paid:.2f}. Thank you.'
PY
save "Confirm payments by mail"

cat > shop/order_export.py <<'PY'
"""The orders of a month for the accountant, as lines of a CSV file."""


def order_rows(orders):
    """`orders` are triples of a number, an amount and a currency."""
    rows = ['order;amount;currency']
    for number, amount, currency in orders:
        rows.append(f'{number};{amount:.2f};{currency}')
    return rows
PY
save "Export orders for the accountant"

cat > shop/api/window.py <<'PY'
"""What the shop window in the browser asks for."""


def product_card(title, price, currency):
    return {'title': title, 'price': f'{currency} {price:.2f}'}
PY
save "Serve product cards to the shop window"

cat > shop/customers/names.py <<'PY'
"""User names, as customers choose them when they sign up."""
import re


def clean_user_name(text):
    value = text.strip().lower()
    if not 3 <= len(value) <= 20:
        raise ValueError('a user name has 3 to 20 characters')
    if not re.fullmatch(r'[a-z0-9_]+', value):
        raise ValueError('a user name has letters, digits and underscores')
    return value
PY
cat > shop/catalogue/numbers.py <<'PY'
"""Article numbers, as they are printed on the shelves."""
import re


def clean_article_number(text):
    value = text.strip().upper()
    if not 3 <= len(value) <= 20:
        raise ValueError('an article number has 3 to 20 characters')
    if not re.fullmatch(r'[A-Z0-9-]+', value):
        raise ValueError('an article number has letters, digits and hyphens')
    return value
PY
cat > tests/test_input.py <<'PY'
import unittest

from shop.catalogue.numbers import clean_article_number
from shop.customers.names import clean_user_name


class InputTest(unittest.TestCase):
    def test_user_name(self):
        self.assertEqual(clean_user_name(" Mina_7 "), "mina_7")

    def test_article_number(self):
        self.assertEqual(clean_article_number("t42-assam"), "T42-ASSAM")
PY
save "Check user names and article numbers"

# ---- the idea that is spread over five files changes for the first time
round_up="from decimal import ROUND_HALF_UP, Decimal"
swap shop/cart/totals.py "from decimal import Decimal" "$round_up"
swap shop/cart/totals.py "    return f'Total: {currency} {total:.2f}'" "    total = total.quantize(Decimal('0.01'), ROUND_HALF_UP)
    return f'Total: {currency} {total:.2f}'"
swap shop/invoices/text.py "from decimal import Decimal" "$round_up"
swap shop/invoices/text.py "    return f'{currency} {price:.2f}'" "    return f\"{currency} {price.quantize(Decimal('0.01'), ROUND_HALF_UP):.2f}\""
swap shop/mail/receipt.py '"""


def' "\"\"\"
$round_up


def"
swap shop/mail/receipt.py "    return" "    paid = paid.quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)
    return"
swap shop/order_export.py '"""


def' "\"\"\"
$round_up


def"
swap shop/order_export.py "        rows.append" "        amount = amount.quantize(Decimal('0.01'), ROUND_HALF_UP)
        rows.append"
swap shop/api/window.py '"""


def' "\"\"\"
$round_up


def"
swap shop/api/window.py "    return" "    price = Decimal(price).quantize(Decimal('0.01'), ROUND_HALF_UP)
    return"
swap tests/test_cart.py '

if __name__' '
    def test_half_a_cent_goes_up(self):
        self.assertEqual(total_line([(Decimal("0.125"), 1)], "EUR"), "Total: EUR 0.13")


if __name__'
save "Round prices half up, as the bank does"

swap shop/tax/rates.py "        (date(2007, 1, 1), '19')," "        (date(2007, 1, 1), '19'),
        (date(2020, 7, 1), '16'),
        (date(2021, 1, 1), '19'),"
swap tests/test_tax.py "    def test_before" '    def test_second_half_of_2020(self):
        self.assertEqual(tax_rate("standard", date(2020, 8, 1)), Decimal("16"))

    def test_before'
save "Know the lower standard tax rate of 2020"

swap shop/cart/totals.py "{total:.2f}" "{total:,.2f}"
swap shop/invoices/text.py "ROUND_HALF_UP):.2f}" "ROUND_HALF_UP):,.2f}"
swap shop/api/window.py "{price:.2f}" "{price:,.2f}"
save "Show a comma between the thousands of a price"

cat > shop/stock/supplier.py <<'PY'
"""The client of the supplier, as delivered. Do not edit: the next delivery replaces it."""


class SupplierClient:
    def __init__(self, levels):
        self._levels = dict(levels)

    def level(self, number):
        return self._levels.get(number, 0)

    def reserve(self, number, count):
        if self.level(number) < count:
            raise LookupError(number)
        self._levels[number] -= count

    def release(self, number, count):
        self._levels[number] = self.level(number) + count
PY
cat > shop/stock/gateway.py <<'PY'
"""The way to the stock at the supplier."""


class StockGateway:
    def __init__(self, client):
        self._client = client

    def level(self, number):
        return self._client.level(number)

    def reserve(self, number, count):
        return self._client.reserve(number, count)

    def release(self, number, count):
        return self._client.release(number, count)
PY
cat > docs/decisions/0001-amounts-are-decimals.md <<'MD'
# 1. Amounts are decimals

Accepted, 2025-01-06.

Amounts are `Decimal` everywhere, never `float`, because sums of floats are off by a cent now and then.
MD
cat > docs/decisions/0002-stock-calls-go-through-a-gateway.md <<'MD'
# 2. Stock calls go through a gateway that adds nothing

Accepted, 2025-05-26.

`shop/stock/gateway.py` only passes each call on to the supplier's client. That looks useless, and it is
meant that way. The supplier's licence allows its client to be called from one module only, and the contract
ends in 2027. The next supplier has another client, and then the gateway is the one file to change.

We keep the gateway although it adds nothing today. We look at this again when the new contract is signed.
MD
cat > tests/test_stock.py <<'PY'
import unittest

from shop.stock.gateway import StockGateway
from shop.stock.supplier import SupplierClient


class StockTest(unittest.TestCase):
    def test_reserve(self):
        stock = StockGateway(SupplierClient({"T42-ASSAM": 5}))
        stock.reserve("T42-ASSAM", 2)
        self.assertEqual(stock.level("T42-ASSAM"), 3)
PY
save "Ask the supplier for the stock through a gateway"

swap shop/mail/receipt.py "{paid:.2f}" "{paid:,.2f}"
save "Fix the receipt, which still showed thousands without a comma"

swap shop/customers/names.py "[a-z0-9_]+" "[a-z0-9_.]+"
swap shop/customers/names.py "letters, digits and underscores" "letters, digits, dots and underscores"
save "Allow dots in user names, as people know them from mail addresses"

swap shop/tax/rates.py "    'food'" "    'e-book': [
        (date(2007, 1, 1), '19'),
        (date(2019, 12, 18), '7'),
    ],
    'food'"
swap tests/test_tax.py "    def test_before" '    def test_e_book(self):
        self.assertEqual(tax_rate("e-book", date(2019, 12, 1)), Decimal("19"))
        self.assertEqual(tax_rate("e-book", date(2020, 1, 1)), Decimal("7"))

    def test_before'
save "Add the tax rates for e-books"

swap shop/cart/totals.py "    total = total.quantize(Decimal('0.01'), ROUND_HALF_UP)" "    digits = 0 if currency == 'JPY' else 2
    total = total.quantize(Decimal(1).scaleb(-digits), ROUND_HALF_UP)"
swap shop/cart/totals.py "{total:,.2f}" "{total:,.{digits}f}"
swap shop/invoices/text.py "    return f\"{currency} {price.quantize(Decimal('0.01'), ROUND_HALF_UP):,.2f}\"" "    if currency == 'JPY':
        return f'JPY {price.quantize(Decimal(1), ROUND_HALF_UP):,}'
    return f\"{currency} {price.quantize(Decimal('0.01'), ROUND_HALF_UP):,.2f}\""
swap shop/mail/receipt.py "    paid = paid.quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)" "    decimals = {'JPY': 0}.get(currency, 2)
    paid = paid.quantize(Decimal(10) ** -decimals, rounding=ROUND_HALF_UP)"
swap shop/mail/receipt.py "{paid:,.2f}" "{paid:,.{decimals}f}"
swap shop/api/window.py "    price = Decimal(price).quantize(Decimal('0.01'), ROUND_HALF_UP)" "    price = Decimal(price).quantize(Decimal('1' if currency == 'JPY' else '0.01'), ROUND_HALF_UP)"
swap shop/api/window.py "{price:,.2f}" "{price:,}"
swap tests/test_cart.py '

if __name__' '
    def test_yen_has_no_decimals(self):
        self.assertEqual(total_line([(Decimal("1200"), 1)], "JPY"), "Total: JPY 1,200")


if __name__'
save "Sell in yen, which has no decimals"

swap shop/order_export.py "        amount = amount.quantize(Decimal('0.01'), ROUND_HALF_UP)
        rows.append(f'{number};{amount:.2f};{currency}')" "        exponent = Decimal('1') if currency == 'JPY' else Decimal('0.01')
        rows.append(f'{number};{amount.quantize(exponent, ROUND_HALF_UP)};{currency}')"
save "Fix the export, which still wrote yen with decimals"

swap shop/catalogue/numbers.py "<= 20" "<= 16"
swap shop/catalogue/numbers.py "3 to 20" "3 to 16"
save "Limit article numbers to the 16 characters that the new scanner reads"

swap shop/tax/rates.py "        (date(1983, 7, 1), '7')," "        (date(1983, 7, 1), '7'),
        (date(2020, 7, 1), '5'),
        (date(2021, 1, 1), '7'),"
save "Know the lower tax rate on food of 2020"

mkdir -p shop/export
touch shop/export/__init__.py
git mv shop/order_export.py shop/export/orders.py
save "Move the order export to a package of its own"

for file in $(git ls-files 'shop/*.py'); do
  text=$(sed "/f\"/!s/'/\"/g" "$file")
  [ -z "$text" ] || printf '%s\n' "$text" > "$file"
done
swap shop/invoices/text.py "f\"{currency} {price.quantize(Decimal('0.01'), ROUND_HALF_UP):,.2f}\"" "f'{currency} {price.quantize(Decimal(\"0.01\"), ROUND_HALF_UP):,.2f}'"
save "Use double quotes everywhere"

sign='sign = "-" if'
swap shop/cart/totals.py '    return f"Total: {currency} {total:,.{digits}f}"' "    $sign total < 0 else \"\"
    return f\"Total: {sign}{currency} {abs(total):,.{digits}f}\""
swap shop/invoices/text.py '    if currency == "JPY":
        return f"JPY {price' "    $sign price < 0 else \"\"
    price = abs(price)
    if currency == \"JPY\":
        return f\"{sign}JPY {price"
swap shop/invoices/text.py "return f'{currency}" "return f'{sign}{currency}"
swap shop/mail/receipt.py '    return f"Dear {name},\nwe received {currency} {paid:' "    minus = \"-\" * (paid < 0)
    return f\"Dear {name},\\nwe received {minus}{currency} {abs(paid):"
swap shop/api/window.py '    return {"title": title, "price": f"{currency} {price:,}"}' "    $sign price < 0 else \"\"
    return {\"title\": title, \"price\": f\"{sign}{currency} {abs(price):,}\"}"
swap tests/test_invoices.py '    def test_lines' '    def test_credit_note(self):
        text = invoice_text(8, [("Returned: Assam", Decimal("-4.20"))], "EUR")
        self.assertEqual(text, "Invoice 8\nReturned: Assam: -EUR 4.20\nTo pay: -EUR 4.20")

    def test_lines'
save "Put the minus sign of a refund before the currency"

swap shop/tax/rates.py '    "food"' '    "restaurant": [
        (date(2007, 1, 1), "19"),
        (date(2020, 7, 1), "5"),
        (date(2021, 1, 1), "7"),
        (date(2024, 1, 1), "19"),
    ],
    "food"'
save "Add the tax rates for the tea room"

printf 'tzdata==2025.2\n' > requirements.lock
save "Update the locked packages"

swap shop/customers/names.py "<= 20" "<= 30"
swap shop/customers/names.py "3 to 20" "3 to 30"
save "Allow user names of up to 30 characters, because sign-up suggests first and last name"

swap shop/cart/totals.py '    total = total.quantize(Decimal(1).scaleb(-digits), ROUND_HALF_UP)' '    if currency == "CHF":
        total = (total * 20).quantize(Decimal(1), ROUND_HALF_UP) / 20
    else:
        total = total.quantize(Decimal(1).scaleb(-digits), ROUND_HALF_UP)'
swap shop/invoices/text.py "    return f'{sign}{currency}" "    if currency == \"CHF\":
        price = (price * 20).quantize(Decimal(1), ROUND_HALF_UP) / 20
    return f'{sign}{currency}"
swap shop/mail/receipt.py '    paid = paid.quantize(Decimal(10) ** -decimals, rounding=ROUND_HALF_UP)' '    step = Decimal("0.05") if currency == "CHF" else Decimal(10) ** -decimals
    paid = (paid / step).quantize(Decimal(1), rounding=ROUND_HALF_UP) * step'
swap shop/export/orders.py '        rows.append(f"' '        if currency == "CHF":
            amount = (amount * 2).quantize(Decimal("0.1"), ROUND_HALF_UP) / 2
        rows.append(f"'
swap shop/api/window.py '    price = Decimal(price)' '    if currency == "CHF":
        price = (Decimal(price) * 20).quantize(Decimal(1), ROUND_HALF_UP) / 20
    price = Decimal(price)'
swap tests/test_cart.py '

if __name__' '
    def test_francs_go_in_steps_of_five(self):
        self.assertEqual(total_line([(Decimal("7.52"), 1)], "CHF"), "Total: CHF 7.50")


if __name__'
save "Round Swiss francs to the next 0.05"

swap shop/tax/rates.py '        (date(2024, 1, 1), "19"),' '        (date(2024, 1, 1), "19"),
        (date(2026, 1, 1), "7"),'
save "Know the tax rate for the tea room from 2026 on"

swap shop/catalogue/numbers.py '[A-Z0-9-]+' '[A-Z][A-Z0-9-]+'
swap shop/catalogue/numbers.py 'letters, digits and hyphens' 'letters, digits and hyphens, and starts with a letter'
save "Refuse article numbers that start with a digit, which the scanner takes for a price"

echo "$dir"
