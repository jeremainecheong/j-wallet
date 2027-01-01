#!/usr/bin/env python3
# ruff: noqa: E501 (what is changed has to be word for word what core says)
"""Puts one mistake at a time into the new version and counts how many a trial notices.

A check that has never said "different" proves little. Each mistake below is one an ordinary change could make: a line
of core's own code, or a migration. Nothing here is ever part of an image; the changed file is laid over the one in it.

    SHADOW_KEEP=/tmp/kept deploy/shadow/try.sh IMAGE     first, while there is traffic (test/shadow/README.md)
    test/shadow/mistakes.py /tmp/kept IMAGE              all of them, two at a time
    test/shadow/mistakes.py /tmp/kept IMAGE fee_down     only these

Ends with 0 when every mistake was noticed.
"""

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = ROOT / "ruby/core"
SECONDS = os.environ.get("SHADOW_SECONDS", "60")
AT_ONCE = int(os.environ.get("AT_ONCE", "2"))

# name: (what is wrong, the file, what it says, what it says instead)
CODE = {
    "fee_down": (
        "the fee is rounded down, a cent less now and then",
        "packs/payments/app/public/payments.rb",
        "(amount_times_bps + 5_000) / 10_000",
        "amount_times_bps / 10_000",
    ),
    "fee_account": (
        "the fee is booked as income from subscriptions",
        "packs/payments/app/services/payments/wallet_payment.rb",
        'Ledger.platform_account(db, "fee_revenue", currency)',
        'Ledger.platform_account(db, "subscription_revenue", currency)',
    ),
    "event_lost": (
        "payments that share a transaction announce nothing",
        "packs/payments/app/services/payments/payment_group.rb",
        "events += @paid.values.map { succeeded(it) }",
        "",
    ),
    "event_field": (
        "the event of a payment no longer says the fee",
        "packs/payments/app/services/payments/wallet_payment.rb",
        "fee_minor: fee, currency: order[:currency] }",
        "currency: order[:currency] }",
    ),
    "error_code": (
        "too little money has another error code",
        "lib/jwallet/core/grpc_support.rb",
        '"insufficient funds", "insufficient_funds"',
        '"insufficient funds", "insufficient_balance"',
    ),
    "other_shops": (
        "a shop's list has the orders of all shops",
        "packs/orders/app/public/orders.rb",
        "scope = db[TABLE].where(merchant_id: merchant[:id])",
        "scope = db[TABLE]",
    ),
    "last_page": (
        "a full last page says that there is more",
        "packs/savings/app/public/savings.rb",
        "rows.size > limit ?",
        "rows.size >= limit ?",
    ),
    "overdraft": (
        "a wallet may be emptied below zero",
        "packs/ledger/app/services/ledger/book.rb",
        "next unless delta.negative? && @rules.fetch(account).floor",
        "next",
    ),
    "refund_twice": (
        "a refund that is done no longer counts towards the limit",
        "packs/payments/app/public/refunds.rb",
        "payment[:amount] - db[TABLE].where(payment_id: payment[:id], status: %w[PENDING SUCCEEDED])",
        "payment[:amount] - db[TABLE].where(payment_id: payment[:id], status: %w[PENDING])",
    ),
    "key_reused": (
        "a key used again for another payment gets the old answer",
        "packs/integration/app/public/idempotency.rb",
        "unless row[:fingerprint] == fingerprint",
        "if row[:fingerprint].nil?",
    ),
    "refusal_forgotten": (
        "a no is not written down",
        "packs/integration/app/public/idempotency.rb",
        "    response = refusal(error, refusals)\n    row =",
        "    return true\n    row =",
    ),
    "oldest_first": (
        "the till lists the oldest sales first",
        "packs/till/app/public/till/sales.rb",
        "scope.reverse(Sequel[:s][:created_at], Sequel[:s][:id])",
        "scope.order(Sequel[:s][:created_at], Sequel[:s][:id])",
    ),
    "slow_lookup": (
        "finding an order reads the whole table",
        "packs/orders/app/public/orders.rb",
        "db[TABLE].where(id: order_id).first",
        "db[TABLE].where(Sequel.cast(:id, String) => order_id).first",
    ),
    "to_oneself": (
        "money can be sent to the same wallet",
        "packs/wallet/app/services/wallet/transfer.rb",
        'raise InvalidRequest, "cannot transfer to the same wallet" if from_wallet_id == to_wallet_id',
        "",
    ),
    "discount_up": (
        "a discount is rounded up",
        "packs/orders/app/services/discounts/terms.rb",
        "price * discount[:percent_bps] / 10_000",
        "(price * discount[:percent_bps] / 10_000r).ceil",
    ),
    "old_balance": (
        "a balance is a second old",
        "packs/wallet/app/public/wallet.rb",
        "row = db[WALLETS].join(Ledger::BALANCES, ledger_account_id: :ledger_account_id).where(which)",
        (
            'row = db.from(Sequel.lit("(SELECT w.*, b.amount FROM wallet.wallets w JOIN ledger.balances b USING (ledger_account_id)) '
            "AS w AS OF SYSTEM TIME '-1s'\")).where(which)"
        ),
    ),
    "shorter_sale": (
        "a sale at the till runs out after 10 minutes, not 15",
        "packs/till/app/public/till/sales.rb",
        "TTL = 15 * 60",
        "TTL = 10 * 60",
    ),
    "one_more_stamp": (
        "a stamp card takes one visit more",
        "packs/rewards/app/services/rewards/programs.rb",
        "def stamps_needed(program) = program[:every] - 1",
        "def stamps_needed(program) = program[:every]",
    ),
    "mixed_up": (
        "payments made together get each other's answers",
        "packs/payments/app/services/payments/payment_group.rb",
        "requests.map { |request| answers.fetch(request, ALONE) }",
        "requests.map { |request| answers.fetch(request, ALONE) }.rotate",
    ),
    "reward_kept": (
        "a refund never returns the reward that paid for a part",
        "packs/payments/app/public/refunds.rb",
        "return 0 if payment[:reward_amount].zero?",
        "return 0",
    ),
}
MIGRATIONS = {
    "migration_fails": (
        "a new column has no default, and there are rows",
        "USE jwallet; ALTER TABLE orders.orders ADD COLUMN channel_name STRING NOT NULL;",
    ),
    "migration_money": (
        "a migration changes the rates of all shops",
        "USE jwallet; UPDATE onboarding.merchants SET fee_bps = fee_bps + 1 WHERE true;",
    ),
}


def try_out(kept, image, name):
    """What the trial said about one mistake: (noticed, seconds, how)."""
    with tempfile.TemporaryDirectory(prefix="mistake-") as folder:
        folder = pathlib.Path(folder)
        folder.chmod(0o755)
        report = folder / "report.json"
        env = {
            **os.environ,
            "SHADOW_FROM": kept,
            "SHADOW_SECONDS": SECONDS,
            "SHADOW_UNTIL_DIFFERENT": "1",
            "SHADOW_REPORT": str(report),
        }
        if name in CODE:
            _, path, says, instead = CODE[name]
            text = (CORE / path).read_text()
            if text.count(says) != 1:
                raise SystemExit(f"{name}: {path} has changed, so this mistake needs a new place")
            changed = folder / "changed.rb"
            changed.write_text(text.replace(says, instead))
            changed.chmod(0o644)
            env["NEW_MOUNT"] = f"{changed}:/app/core/{path}:ro"
        elif name in MIGRATIONS:
            shutil.copytree(ROOT / "db", folder / "db")
            (folder / "db/migrations/9999_mistake.sql").write_text(MIGRATIONS[name][1] + "\n")
            env["SHADOW_MIGRATIONS"] = str(folder / "db")
        began = time.monotonic()
        run = subprocess.run(
            [ROOT / "deploy/shadow/try.sh", image], env=env, capture_output=True, text=True, check=False
        )
        took = time.monotonic() - began
        said = json.loads(report.read_text()) if report.exists() else None
        return run.returncode, took, how(run, said), run.stdout + run.stderr


def how(run, said):
    if not said:
        return next(
            (line for line in run.stderr.splitlines() if line.startswith(("NOT READY", "NO VERDICT"))), "nothing"
        )
    if said["differences"]:
        first = said["differences"][0]
        return f"answer {said['answers']}: {first['call']} {first['field']}, {first['old']} became {first['new']}"
    if said["slower"]:
        first = said["slower"][0]
        return f"slower: {first['call']}, {first['old']} to {first['new']} ms"
    if said["books"]:
        return f"the books: {said['books'][0]['field']}"
    return f"nothing in {said['answers']} answers of {said['calls']} kinds"


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    kept, image, *names = sys.argv[1:]
    about = {name: it[0] for name, it in (CODE | MIGRATIONS).items()}
    names = names or list(about)
    noticed = 0

    def one(name):
        code, took, found, output = try_out(kept, image, name)
        word = {0: "MISSED", 1: "noticed"}.get(code, "NO VERDICT")
        print(f"{word:10} {name:18} {about[name]}\n{'':10} {took:3.0f} s, {found}", flush=True)
        if code not in (0, 1):
            print(output[-3000:], flush=True)
        return code == 1

    with ThreadPoolExecutor(AT_ONCE) as pool:
        noticed = sum(pool.map(one, names))
    print(f"\n{noticed} of {len(names)} mistakes noticed")
    raise SystemExit(noticed != len(names))


if __name__ == "__main__":
    main()
