"""A small shop world in a real database, and a lake beside it. Needs test/lake/run.sh, which starts both."""

import json
import os
import time
import uuid
from collections import Counter
from dataclasses import replace
from decimal import Decimal

import psycopg
import pytest

ROOT = "postgresql://root@localhost:26290/jwallet?sslmode=disable"


def pytest_collection_modifyitems(items):
    if not os.environ.get("LAKE_TESTS"):
        for item in items:
            if "world" in getattr(item, "fixturenames", ()):
                item.add_marker(pytest.mark.skip(reason="needs a database: make test-lake"))


class World:
    """Writes what core would, in one transaction for each thing that happens."""

    def __init__(self, conn):
        self.conn = conn
        self.fees = self.account("platform", None, "fees")

    def account(self, owner_type, owner, purpose):
        row = self.conn.execute(
            """INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
               VALUES (%s, %s, %s, 'USD', false)
               ON CONFLICT (owner_type, owner_id, purpose, currency) DO UPDATE SET purpose = excluded.purpose RETURNING id""",
            (owner_type, owner, purpose),
        ).fetchone()
        return row[0]

    def shop(self, name="Fern & Field"):
        shop = uuid.uuid4()
        self.conn.execute("INSERT INTO onboarding.merchants (id, name) VALUES (%s, %s)", (shop, name))
        return shop, self.account("merchant", shop, "available")

    def buyer(self):
        buyer, wallet = uuid.uuid4(), uuid.uuid4()
        with self.conn.transaction():
            self.conn.execute(
                "INSERT INTO identity.buyer_accounts (buyer_id, email) VALUES (%s, %s)", (buyer, f"{buyer}@example.com")
            )
            account = self.account("wallet", wallet, "available")
            self.conn.execute(
                "INSERT INTO wallet.wallets (id, owner_id, currency, ledger_account_id) VALUES (%s, %s, 'USD', %s)",
                (wallet, buyer, account),
            )
            self.event("jwallet.ledger.v1", wallet, "wallet.opened", wallet_id=wallet, owner_id=buyer, currency="USD")
        return buyer, wallet, account

    def order(self, shop, amount):
        order = uuid.uuid4()
        self.conn.execute(
            """INSERT INTO orders.orders (id, merchant_id, intent, amount, currency, merchant_reference)
               VALUES (%s, %s, 'CAPTURE', %s, 'USD', 'for Bob Smith')""",
            (order, shop, amount),
        )
        return order

    def pay(self, shop, buyer, amount=1000, at=None, order=None):
        """An order and its payment, on another day when `at` says so."""
        order, payment = order or self.order(shop[0], amount), uuid.uuid4()
        with self.conn.transaction():
            journal = self.journal("wallet_payment", payment, [(buyer[2], -amount), (shop[1], amount - 30), (self.fees, 30)], at)
            self.conn.execute(
                """INSERT INTO payments.payments (id, order_id, method, wallet_id, amount, fee, currency, status, journal_id,
                                                  created_at, receipt_email)
                   VALUES (%s, %s, 'WALLET', %s, %s, 30, 'USD', 'SUCCEEDED', %s, COALESCE(%s, now()), 'bob@example.com')""",
                (payment, order, buyer[1], amount, journal, at),
            )
            self.conn.execute("UPDATE orders.orders SET status = 'COMPLETED', completed_at = now() WHERE id = %s", (order,))
            self.event("jwallet.payments.v1", order, "payment.succeeded", payment_id=payment, order_id=order, merchant_id=shop[0],
                       method="WALLET", amount_minor=amount, fee_minor=30, currency="USD")  # fmt: skip
        return payment

    def journal(self, kind, about, lines, at=None):
        (journal,) = self.conn.execute(
            """INSERT INTO ledger.journals (kind, reference_type, reference_id, created_at)
               VALUES (%s, 'payment', %s, COALESCE(%s, now())) RETURNING id""",
            (kind, about, at),
        ).fetchone()
        for account, amount in lines:
            self.line(journal, account, amount, at)
        return journal

    def line(self, journal, account, amount, at=None):
        self.conn.execute(
            """INSERT INTO ledger.postings (journal_id, ledger_account_id, amount, currency, created_at)
               VALUES (%s, %s, %s, 'USD', COALESCE(%s, now()))""",
            (journal, account, amount, at),
        )

    def event(self, topic, key, event_type, **payload):
        self.conn.execute(
            "INSERT INTO integration.outbox (topic, partition_key, event_type, payload) VALUES (%s, %s, %s, %s)",
            (topic, str(key), event_type, json.dumps(payload, default=str)),
        )

    def leaves(self, buyer):
        self.conn.execute("UPDATE identity.buyer_accounts SET deleted_at = now() WHERE buyer_id = %s", (buyer[0],))

    def now(self) -> Decimal:
        return self.conn.execute("SELECT cluster_logical_timestamp()").fetchone()[0]


class Lake:
    def __init__(self):
        from jwallet_lake import engine
        from jwallet_lake.feeds import Feeds
        from jwallet_lake.landing import Landing
        from jwallet_lake.settings import Settings
        from jwallet_lake.store import Store

        self.settings = Settings(
            database=ROOT.replace("root@", "python_lake@"), storage="http://localhost:8390", send_every=1, master="local[2]"
        )
        self.store, self.landing = Store(self.settings.database), Landing(self.settings)
        self.feeds = Feeds(self.settings, self.landing)
        self.spark = engine.start(self.settings)
        self.spark.conf.set("spark.sql.shuffle.partitions", "4")

    def load(self):
        from jwallet_lake.load import load

        return load(self.spark, self.store, self.feeds, self.landing)

    def catch_up(self, world):
        """Loads until everything that has happened so far is in. The last load, with what all of them added."""
        until, deadline, added = world.now(), time.monotonic() + 90, Counter()
        while time.monotonic() < deadline:
            if done := self.load():
                added.update(done.added)
                if done.cut.at >= until:
                    return replace(done, added=added)
            time.sleep(0.5)
        raise AssertionError("the lake did not catch up")

    def differences(self):
        from jwallet_lake.audit import compare

        return compare(self.spark, self.store, self.store.newest())[1]

    def table(self, name):
        from jwallet_lake import engine

        return engine.read(self.spark, name, self.store.newest())


@pytest.fixture(scope="session")
def world():
    with psycopg.connect(ROOT, autocommit=True) as conn:
        conn.execute("SET CLUSTER SETTING kv.rangefeed.enabled = true")
        yield World(conn)


@pytest.fixture(scope="session")
def lake(world):
    lake = Lake()
    yield lake
    with lake.store.connect() as conn:
        lake.feeds.stop(conn)
    lake.spark.stop()
