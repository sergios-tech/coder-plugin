#!/usr/bin/env bash
# Create a scratch git repo with a change to review.
#   bash make-review-repo.sh <dir>
# A small shop whose last branch brings three planted bugs: an off-by-one limit, a lost
# permission check, and a caller that still uses the old unit (cents, now whole units).
# Its tests pass on both branches. Refuses when <dir> exists and is not empty.
set -euo pipefail

[ "$#" -eq 1 ] && [ -n "$1" ] || { echo "usage: bash make-review-repo.sh <dir>" >&2; exit 2; }
if [ -e "$1" ] && { [ ! -d "$1" ] || [ -n "$(ls -A "$1")" ]; }; then
  echo "make-review-repo: $1 exists and is not empty" >&2
  exit 1
fi
dir=$1; mkdir -p "$dir/shop" "$dir/tests"; cd "$dir"
git init -q -b main; git config user.email test@example.com; git config user.name test; git config commit.gpgsign false
cat > shop/orders.py <<'PY'
"""Orders of the shop. Amounts are whole cents."""

FREE_SHIPPING_FROM = 5000
SHIPPING = 490
ORDERS = {}


def shipping(total):
    """Shipping in cents. Orders of 50.00 and more ship free."""
    return 0 if total >= FREE_SHIPPING_FROM else SHIPPING


def order_total(items):
    """Total in cents, with shipping. items: (price in cents, quantity)."""
    total = sum(price * quantity for price, quantity in items)
    return total + shipping(total)


def cancel(order_id, user):
    """Only the owner or an admin may cancel."""
    order = ORDERS[order_id]
    if user != order["owner"] and user != "admin":
        raise PermissionError("not your order")
    order["state"] = "cancelled"
    return order
PY
cat > shop/invoice.py <<'PY'
from shop.orders import order_total


def invoice_line(items):
    """The total as text, such as 'Total: 12.50'."""
    cents = order_total(items)
    return f"Total: {cents // 100}.{cents % 100:02d}"
PY
touch shop/__init__.py tests/__init__.py
cat > tests/test_orders.py <<'PY'
import unittest
from shop.orders import order_total


class Orders(unittest.TestCase):
    def test_small_order_pays_shipping(self):
        self.assertEqual(order_total([(1000, 1)]), 1490)
PY
printf '__pycache__/\n*.pyc\n' > .gitignore
git add -A; git commit -qm 'Shop with orders and invoices'
git switch -qc discount
python3 - <<'PY'
import pathlib


def swap(text, old, new):
    """The old text has to be there, or a planted bug would be missing."""
    if old not in text:
        raise SystemExit("make-review-repo: not there: " + old)
    return text.replace(old, new)


p = pathlib.Path("shop/orders.py"); t = p.read_text()
t = swap(t, "return 0 if total >= FREE_SHIPPING_FROM", "return 0 if total > FREE_SHIPPING_FROM")
t = swap(t, 'def order_total(items):\n    """Total in cents, with shipping. items: (price in cents, quantity)."""\n    total = sum(price * quantity for price, quantity in items)\n    return total + shipping(total)',
 'def order_total(items, discount=0):\n    """Total in whole units, with shipping. discount: percent taken off the goods."""\n    total = sum(price * quantity for price, quantity in items)\n    total -= total * discount // 100\n    return (total + shipping(total)) / 100')
t = swap(t, '    if user != order["owner"] and user != "admin":\n        raise PermissionError("not your order")\n', '    if order["state"] == "cancelled":\n        return order\n')
p.write_text(t)
q = pathlib.Path("tests/test_orders.py"); q.write_text(swap(q.read_text(), "1490)", "14.90)") + '\n    def test_discount(self):\n        self.assertEqual(order_total([(10000, 1)], discount=10), 90.0)\n')
PY
git commit -qam 'Add a discount and return totals in whole units'
