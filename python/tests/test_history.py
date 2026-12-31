"""The made-up years of books (jwallet_loadgen.history), checked without a database: from the rows it would load."""

import csv
import io
import uuid
from collections import defaultdict
from datetime import datetime

import pytest

pytest.importorskip("numpy")

from jwallet_loadgen.history import PARTS, PLATFORM, PURPOSES, TABLES, Books, Size  # noqa: E402

NOW = datetime.fromisoformat("2026-12-30T13:00:00+00:00").timestamp()
Rows = dict[str, list[dict[str, str]]]


def _id() -> str:
    return str(uuid.uuid4())


@pytest.fixture(scope="module")
def books() -> Books:
    known = {
        "buyers": [{k: _id() for k in ("id", "wallet", "account")} for _ in range(20)],
        "shops": [{k: _id() for k in ("id", *PURPOSES)} for _ in range(5)],
    }
    return Books(Size(3_000, 60_000, 300, 4_000, 400), known, {p: _id() for p in PLATFORM}, NOW)


@pytest.fixture(scope="module")
def rows(books: Books) -> Rows:
    out = {}
    for name, (_, columns) in TABLES.items():
        text = b"".join(chunk for part in range(PARTS) for chunk in books.rows(name, part)).decode()
        names = columns.split(", ")
        lines = list(csv.reader(io.StringIO(text)))
        assert lines and {len(line) for line in lines} == {len(names)}, name
        out[name] = [dict(zip(names, line, strict=True)) for line in lines]
    return out


def test_every_journal_sums_to_zero_and_every_balance_to_its_lines(books: Books, rows: Rows) -> None:
    journals, accounts = defaultdict(int), defaultdict(int)
    for line in rows["ledger.postings"]:
        journals[line["journal_id"]] += int(line["amount"])
        accounts[line["ledger_account_id"]] += int(line["amount"])
    assert not any(journals.values())
    assert journals.keys() == {j["id"] for j in rows["ledger.journals"]}
    assert len(rows["ledger.postings"]) == books.entries
    balances = {b["ledger_account_id"]: int(b["amount"]) for b in rows["ledger.balances"]}
    assert all(accounts[account] == amount for account, amount in balances.items())
    assert all(balances.get(account, amount) == amount for account, amount in accounts.items())


def test_no_wallet_is_ever_below_zero(books: Books, rows: Rows) -> None:
    wallets = {books.account_id[b].tobytes().decode() for b in range(books.size.buyers)}
    held = defaultdict(int)
    for line in sorted(rows["ledger.postings"], key=lambda x: x["created_at"]):
        if line["ledger_account_id"] in wallets:
            held[line["ledger_account_id"]] += int(line["amount"])
            assert held[line["ledger_account_id"]] >= 0, line


def test_what_is_released_and_paid_out_is_what_the_lines_say(rows: Rows) -> None:
    lines = {line["id"]: line for line in rows["ledger.postings"]}
    released = defaultdict(int)
    for item in rows["funds.release_items"]:
        released[item["release_id"]] += int(lines[item["posting_id"]]["amount"])
    assert not any(released.values())  # what came in, and the release that took it out
    assert released.keys() == {r["id"] for r in rows["funds.releases"]}
    assert all(lines[i["posting_id"]]["journal_id"] == i["journal_id"] for i in rows["funds.release_items"])
    assert all(int(lines[i["posting_id"]]["amount"]) == int(i["amount"]) for i in rows["funds.payout_items"])


def test_rows_point_at_rows_that_are_there(rows: Rows) -> None:
    there = {name: {row.get("id") for row in table} for name, table in rows.items()}
    for name, column, target in [
        ("ledger.journals", "reference_id", None),
        ("payments.payments", "order_id", "orders.orders"),
        ("payments.payments", "payment_attempt_id", "payments.payment_attempts"),
        ("payments.payments", "journal_id", "ledger.journals"),
        ("payments.refunds", "payment_id", "payments.payments"),
        ("payments.refunds", "journal_id", "ledger.journals"),
        ("payments.refunds", "resolution_journal_id", "ledger.journals"),
        ("wallet.transfers", "journal_id", "ledger.journals"),
        ("wallet.topups", "payment_attempt_id", "payments.payment_attempts"),
        ("wallet.topups", "journal_id", "ledger.journals"),
        ("rewards.visits", "payment_id", "payments.payments"),
        ("rewards.visits", "member_id", "rewards.members"),
        ("rewards.visits", "program_id", "rewards.programs"),
        ("funds.releases", "journal_id", "ledger.journals"),
        ("funds.payouts", "settle_journal_id", "ledger.journals"),
        ("cases.disputes", "payment_id", "payments.payments"),
        ("cases.dispute_movements", "journal_id", "ledger.journals"),
        ("cases.dispute_movements", "hold_id", "funds.holds"),
        ("funds.holds", "end_journal_id", "ledger.journals"),
    ]:
        if target is None:
            named = "payments.payments payments.refunds cases.disputes funds.holds funds.releases funds.payouts"
            whose = set().union(*(there[t] for t in f"{named} wallet.transfers wallet.topups".split()))
        else:
            whose = there[target]
        missing = {row[column] for row in rows[name]} - whose - {r"\N"}
        assert not missing, (name, column, len(missing))


def test_a_reward_is_used_as_often_as_it_was_earned_or_is_still_there(rows: Rows) -> None:
    left = defaultdict(int)
    for visit in rows["rewards.visits"]:
        left[visit["member_id"]] += int(visit["earned"]) - int(visit["used"])
    assert any(int(m["credit"]) for m in rows["rewards.members"])
    assert all(left[m["id"]] == int(m["credit"]) for m in rows["rewards.members"])


def test_nothing_is_dated_after_now(rows: Rows) -> None:
    for name, table in rows.items():
        assert max(row.get("created_at") or "" for row in table) < "2026-12-30 13:00:01", name


def test_it_looks_like_shopping(books: Books) -> None:
    facts = books.summary()
    assert facts["payments"] == 60_000
    assert facts["refunds"] and facts["disputes"] and facts["rewards used"]
    assert facts["busiest day beside an average one"] > 1.3
