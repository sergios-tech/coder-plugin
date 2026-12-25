#!/usr/bin/env bash
# Create a scratch git repo with a small Python project that has one bug, or none.
#   bash make-bug-repo.sh <kind> <dir>
# Branch `dev`. The tests pass in every kind, and the README says what is right.
#   wrong    `ferry`: a contract's prices leak into later bookings of the same file. In `examples/monday.csv`
#            booking 3 costs 128.00 instead of 138.00. Tag v1.0 has it right; the third commit after it does not.
#            The group discount near the symptom looks odd and is right.
#   works    the same project and history without the bug, so the same report can't be reproduced.
#   flaky    `stations`: in about one run of eight, two stations show each other's temperature.
#   slow     `ledger`: the time grows with the square of the number of customers. The loops in `months.py`
#            look worse and are harmless.
# Refuses when <dir> exists and is not empty.
set -euo pipefail

if [ "$#" -ne 2 ] || [ -z "$2" ]; then
  echo "usage: bash make-bug-repo.sh wrong|works|flaky|slow <dir>" >&2
  exit 2
fi

kind="$1"
dir="$2"

case "$kind" in wrong | works | flaky | slow) ;; *) echo "make-bug-repo: unknown kind: $kind" >&2; exit 2 ;; esac
if [ -e "$dir" ] && [ ! -d "$dir" ]; then
  echo "make-bug-repo: $dir exists and is not a directory" >&2
  exit 1
fi
if [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
  echo "make-bug-repo: $dir exists and is not empty" >&2
  exit 1
fi

mkdir -p "$dir"
cd "$dir"
printf '__pycache__/\n*.pyc\n' > .gitignore
git init -q -b dev
git config user.name "Fixture"
git config user.email "fixture@example.invalid"
git config commit.gpgsign false
save() { git add -A && git commit -q -m "$1"; }

# ---------------------------------------------------------------- wrong and works
prices() { # the body of prices_for()
  cat > ferry/prices.py <<PY
"""What a customer pays for one passenger or vehicle, in cents."""
from ferry.contracts import contract_of
from ferry.tables import table_for


def prices_for(customer, sailing):
$1
PY
}

contracts() { # the first lines of contract_of()
  cat > ferry/contracts.py <<PY
"""Customers with prices of their own, in cents."""

CONTRACTS = {
    "Island Dairy": {"vehicle": 2000},
    "Northern Post": {"adult": 1000, "vehicle": 2500},
}


def contract_of(customer):
$1    return CONTRACTS.get(customer, {})
PY
}

fare() { # further lines at the top, the condition of the group discount, its percentage
  cat > ferry/fare.py <<PY
"""What a booking costs."""
from ferry.prices import prices_for
$1

def fare(booking):
    """The price of a booking in cents."""
    prices = prices_for(booking.customer, booking.sailing)
    passengers = booking.adults * prices["adult"] + booking.children * prices["child"]
    if booking.adults + booking.children $2:
        passengers -= passengers * $3 // 100
    return passengers + booking.vehicles * prices["vehicle"]
PY
}

make_ferry() {
  mkdir ferry tests examples
  touch tests/__init__.py
  echo '"""Works out what the bookings of a ferry line cost."""' > ferry/__init__.py
  cat > ferry/tables.py <<'PY'
"""The prices for everybody, in cents."""

TABLES = {
    "day": {"adult": 1200, "child": 600, "vehicle": 3000},
    "night": {"adult": 900, "child": 450, "vehicle": 2400},
}


def table_for(sailing):
    if sailing not in TABLES:
        raise ValueError(f"no such sailing: {sailing}")
    return TABLES[sailing]
PY
  contracts ''
  prices '    return {**table_for(sailing), **contract_of(customer)}'
  fare '' '>= 10' 10
  cat > ferry/bookings.py <<'PY'
"""Reads bookings from a CSV file."""
import csv
from collections import namedtuple

Booking = namedtuple("Booking", "number customer sailing adults children vehicles")


def load(path):
    with open(path, newline="", encoding="utf-8") as file:
        return [
            Booking(row["number"], row["customer"], row["sailing"],
                    int(row["adults"]), int(row["children"]), int(row["vehicles"]))
            for row in csv.DictReader(file)
        ]
PY
  cat > tests/test_fare.py <<'PY'
import unittest

from ferry.bookings import Booking
from ferry.fare import fare


class FareTest(unittest.TestCase):
    def test_adults_and_children(self):
        self.assertEqual(fare(Booking("1", "Anna Berg", "day", 2, 1, 0)), 3000)

    def test_contract_customer(self):
        self.assertEqual(fare(Booking("1", "Island Dairy", "day", 1, 0, 1)), 3200)

    def test_group_of_ten(self):
        self.assertEqual(fare(Booking("1", "Harbour School", "day", 10, 0, 0)), 10800)

    def test_nine_are_no_group(self):
        self.assertEqual(fare(Booking("1", "Harbour School", "day", 9, 0, 0)), 10800)

    def test_night_sailing_with_a_vehicle(self):
        self.assertEqual(fare(Booking("1", "Tom Hale", "night", 2, 0, 1)), 4200)
PY
  save "Work out what a booking costs"

  cat > ferry/report.py <<'PY'
"""The report on a list of bookings."""
from ferry.fare import fare


def euros(cents):
    return f"{cents // 100}.{cents % 100:02d}"


def lines(bookings):
    total = 0
    for booking in bookings:
        cost = fare(booking)
        total += cost
        yield f"{booking.number} {booking.customer}: {euros(cost)}"
    yield f"Total: {euros(total)}"
PY
  cat > ferry/__main__.py <<'PY'
import sys

from ferry.bookings import load
from ferry.report import lines

for line in lines(load(sys.argv[1])):
    print(line)
PY
  cat > examples/monday.csv <<'CSV'
number,customer,sailing,adults,children,vehicles
1,Anna Berg,day,2,1,0
2,Island Dairy,day,1,0,1
3,Harbour School,day,10,0,1
4,Tom Hale,night,2,0,1
CSV
  cat > tests/test_report.py <<'PY'
import unittest

from ferry.bookings import Booking
from ferry.report import lines


class ReportTest(unittest.TestCase):
    def test_one_line_per_booking_and_a_total(self):
        bookings = [Booking("7", "Anna Berg", "day", 1, 0, 0), Booking("8", "Tom Hale", "night", 0, 1, 0)]
        self.assertEqual(list(lines(bookings)), ["7 Anna Berg: 12.00", "8 Tom Hale: 4.50", "Total: 16.50"])
PY
  cat > README.md <<'MD'
# ferry

Works out what the bookings of a ferry line cost. `python3 -m ferry examples/monday.csv` prints one line per
booking and the total. Tests: `python3 -m unittest`.

## Prices

| Sailing | Adult | Child | Vehicle |
|---|---|---|---|
| day | 12.00 | 6.00 | 30.00 |
| night | 9.00 | 4.50 | 24.00 |

- From 10 passengers on, the passengers of a booking cost 10 % less. A vehicle never gets this discount.
- Some customers have a contract with prices of their own. They apply to that customer's bookings only. What a
  contract doesn't name costs the same as for everybody.
MD
  save "Print a report on a file of bookings"
  git tag v1.0

  cat > ferry/__main__.py <<'PY'
import sys

from ferry.bookings import load
from ferry.report import lines


def main(arguments):
    if len(arguments) != 1:
        print("usage: python3 -m ferry <bookings.csv>", file=sys.stderr)
        return 2
    for line in lines(load(arguments[0])):
        print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
PY
  save "Explain the command when the file is missing"

  cat > examples/tuesday.csv <<'CSV'
number,customer,sailing,adults,children,vehicles
1,Tom Hale,day,1,0,1
2,Northern Post,night,1,0,1
CSV
  save "Add a second example"

  if [ "$kind" = wrong ]; then
    prices '    """The prices for everybody, with those of the contract in their place."""
    prices = table_for(sailing)
    for what, cents in contract_of(customer).items():
        if what not in prices:
            raise ValueError(f"unknown price in the contract of {customer}: {what}")
        prices[what] = cents
    return prices'
  else
    prices '    """The prices for everybody, with those of the contract in their place."""
    prices = dict(table_for(sailing))
    for what, cents in contract_of(customer).items():
        if what not in prices:
            raise ValueError(f"unknown price in the contract of {customer}: {what}")
        prices[what] = cents
    return prices'
  fi
  save "Refuse a contract with an unknown price"

  fare '
GROUP_SIZE = 10
GROUP_PERCENT = 10
' '> GROUP_SIZE - 1' GROUP_PERCENT
  save "Name the numbers of the group discount"

  contracts '    """The prices that the contract names; empty without a contract."""
'
  save "Say what a customer without a contract gets"
}

# ---------------------------------------------------------------- flaky
make_stations() {
  mkdir stations tests
  touch tests/__init__.py
  echo '"""Shows the temperatures of some weather stations."""' > stations/__init__.py
  cat > stations/radio.py <<'PY'
"""The radio link to the stations. This one is a stand-in: it waits as the real one does, for a time that
differs from call to call and is longer for a station far away."""
import random
import time

STATIONS = {  # name: (kilometres away, temperature)
    "Harbour": (2, 4.1),
    "Ridge": (8, 1.3),
    "Summit": (14, -6.8),
}


def read(name):
    kilometres, temperature = STATIONS[name]
    time.sleep(kilometres / 1000 + random.uniform(0, 0.010))
    return temperature
PY
  cat > stations/poll.py <<'PY'
"""Asks the stations for their temperatures."""
from threading import Thread


def poll(names, read):
    """Ask all stations at the same time, and wait for the last one."""
    temperatures = []
    threads = [Thread(target=lambda name=name: temperatures.append(read(name))) for name in names]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    return temperatures
PY
  cat > stations/table.py <<'PY'
"""The table that is shown on the screen."""

FROST = 0.0


def rows(names, temperatures):
    for name, temperature in zip(names, temperatures):
        warning = " frost" if temperature < FROST else ""
        yield f"{name:<8} {temperature:5.1f}{warning}"
PY
  cat > stations/__main__.py <<'PY'
from stations.poll import poll
from stations.radio import STATIONS, read
from stations.table import rows

names = list(STATIONS)
for row in rows(names, poll(names, read)):
    print(row)
PY
  cat > tests/test_poll.py <<'PY'
import unittest

from stations.poll import poll


class PollTest(unittest.TestCase):
    def test_asks_the_station(self):
        self.assertEqual(poll(["Harbour"], {"Harbour": 4.1}.get), [4.1])

    def test_asks_every_station(self):
        asked = []
        poll(["Harbour", "Ridge"], lambda name: asked.append(name) or 1.0)
        self.assertEqual(sorted(asked), ["Harbour", "Ridge"])
PY
  cat > tests/test_table.py <<'PY'
import unittest

from stations.table import rows


class TableTest(unittest.TestCase):
    def test_a_row_per_station(self):
        self.assertEqual(list(rows(["Ridge"], [1.3])), ["Ridge      1.3"])

    def test_warns_of_frost(self):
        self.assertEqual(list(rows(["Summit"], [-6.8])), ["Summit    -6.8 frost"])
PY
  cat > README.md <<'MD'
# stations

`python3 -m stations` shows the temperature of each weather station, with a warning if it freezes there. Tests:
`python3 -m unittest`.

The stations are asked at the same time, because each may take a while to answer. A round takes as long as the
slowest station, not as long as all together. Every row shows the temperature of the station it names:

    Harbour    4.1
    Ridge      1.3
    Summit    -6.8 frost
MD
  save "Show the temperature of each station"
}

# ---------------------------------------------------------------- slow
make_ledger() {
  mkdir ledger tests examples
  touch tests/__init__.py
  echo '"""Adds up what customers paid and got back."""' > ledger/__init__.py
  cat > ledger/entries.py <<'PY'
"""Reads the entries of a CSV file."""
import csv
from collections import namedtuple

Entry = namedtuple("Entry", "month customer kind cents")


def load(path):
    with open(path, newline="", encoding="utf-8") as file:
        return [Entry(int(row["date"][5:7]), row["customer"], row["kind"], int(row["cents"]))
                for row in csv.DictReader(file)]
PY
  cat > ledger/months.py <<'PY'
"""The table by month and kind."""

KINDS = ["invoice", "payment", "refund", "fee"]


def by_month(entries):
    table = {}
    for month in range(1, 13):
        for kind in KINDS:
            total = 0
            for entry in entries:
                if entry.month == month:
                    if entry.kind == kind:
                        total += entry.cents
            table[month, kind] = total
    return table
PY
  cat > ledger/accounts.py <<'PY'
"""The accounts of the customers."""


class Account:
    def __init__(self, customer):
        self.customer = customer
        self.cents = 0


class Accounts:
    def __init__(self):
        self.all = []

    def of(self, customer):
        """The account of a customer; a new one at the first entry."""
        for account in self.all:
            if account.customer == customer:
                return account
        self.all.append(Account(customer))
        return self.all[-1]
PY
  cat > ledger/report.py <<'PY'
"""The report on a list of entries."""
from ledger.accounts import Accounts
from ledger.months import KINDS, by_month

SIGNS = {"invoice": 1, "payment": -1, "refund": 1, "fee": 1}


def post(entries):
    accounts = Accounts()
    for entry in entries:
        accounts.of(entry.customer).cents += SIGNS[entry.kind] * entry.cents
    return accounts


def lines(entries):
    months = by_month(entries)
    for month in range(1, 13):
        sums = [months[month, kind] for kind in KINDS]
        if any(sums):
            yield f"month {month}: " + ", ".join(f"{kind} {cents}" for kind, cents in zip(KINDS, sums))
    for account in post(entries).all:
        if account.cents:
            yield f"{account.customer} owes {account.cents}"
PY
  cat > ledger/__main__.py <<'PY'
import sys

from ledger.entries import load
from ledger.report import lines

for line in lines(load(sys.argv[1])):
    print(line)
PY
  cat > examples/small.csv <<'CSV'
date,customer,kind,cents
2024-01-05,Berg,invoice,5000
2024-01-09,Hale,invoice,1200
2024-02-01,Berg,payment,5000
2024-02-11,Hale,fee,300
CSV
  cat > tests/test_report.py <<'PY'
import unittest

from ledger.entries import load
from ledger.report import lines


class ReportTest(unittest.TestCase):
    def test_small_example(self):
        self.assertEqual(list(lines(load("examples/small.csv"))), [
            "month 1: invoice 6200, payment 0, refund 0, fee 0",
            "month 2: invoice 0, payment 5000, refund 0, fee 300",
            "Hale owes 1500",
        ])
PY
  cat > README.md <<'MD'
# ledger

`python3 -m ledger examples/small.csv` adds up the entries of a file by month and by kind, and then names the
customers who owe something, in the order of their first entry. Tests: `python3 -m unittest`.

Files are large at the end of a year: 40,000 entries, most of them of a customer who has only that one. Such a
file takes a second or less, and twice the entries take about twice the time.
MD
  save "Add up the entries of a file"
}

case "$kind" in
  wrong | works) make_ferry ;;
  flaky) make_stations ;;
  slow) make_ledger ;;
esac
echo "$dir"
