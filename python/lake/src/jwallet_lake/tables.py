"""What the lake keeps, and how each table is asked for.

Only what is listed here ever leaves the database. Names, addresses and anything a person typed are not listed,
so nobody has to remember to take them out later. The ids of people and of their wallets are, and `people` says where,
because those go when the person does (forget.py).
"""

from dataclasses import dataclass

TEXT, WHOLE, MOMENT = "string", "bigint", "timestamp"
# The database's own clock: nanoseconds, then a counter for what happened within one.
COMMITTED = "decimal(29,10)"
# After the name of a column on its way here. Under its own name the database would send a key as 16 bytes, whatever we ask for.
SENT = "_sent"


@dataclass(frozen=True)
class Table:
    name: str
    source: str
    key: str
    columns: dict[str, str]
    # Rows of the ledger never change. An order does, and then its newest version counts.
    changes: bool = False
    people: tuple[str, ...] = ()
    # Nothing is left of a row that is only about somebody when they go.
    only_about_them: bool = False
    # What the database keeps the table in order of.
    ordered_by: str = ""

    @property
    def sliced_by(self) -> str:
        return self.ordered_by or self.key

    def asked(self) -> str:
        """The columns, for SQL. Ids and moments travel as text, which every reader of Parquet understands."""
        asked = [self._ask(name, kind) for name, kind in self.columns.items()]
        return f"{', '.join(asked)}, crdb_internal_mvcc_timestamp::STRING AS committed"

    def _ask(self, name: str, kind: str) -> str:
        if name == "payload":
            taken_out = "".join(f" #- '{{{path}}}'" for path in NEVER_SENT)
            return f"(payload{taken_out})::STRING AS payload{SENT}"
        return f"{name}::{'INT8' if kind == WHOLE else 'STRING'} AS {name}{SENT}"

    @property
    def stored(self) -> dict[str, str]:
        extra = {"people": "array<string>"} if self.name == "events" else {}
        return {**self.columns, **extra, "committed": COMMITTED}


# Taken out by the database itself, so that they are never written anywhere outside it. events.py
# drops every field it does not know as well, and a test holds the two together.
NEVER_SENT = ["invoice,customer_name", "invoice,customer_email", "order,merchant_reference", "bank_name", "last4", "invoice_url"]

ACCOUNTS = Table(
    "accounts",
    "ledger.ledger_accounts",
    "id",
    {"id": TEXT, "owner_type": TEXT, "owner_id": TEXT, "purpose": TEXT, "currency": TEXT, "created_at": MOMENT},
    changes=True,
    people=("owner_id",),
)
JOURNALS = Table(
    "journals",
    "ledger.journals",
    "id",
    {
        "id": TEXT,
        "kind": TEXT,
        "reference_type": TEXT,
        "reference_id": TEXT,
        "reverses_journal_id": TEXT,
        "created_at": MOMENT,
    },
)
LINES = Table(
    "lines",
    "ledger.postings",
    "id",
    {"id": TEXT, "journal_id": TEXT, "ledger_account_id": TEXT, "amount": WHOLE, "currency": TEXT, "created_at": MOMENT},
    ordered_by="journal_id",
)
EVENTS = Table(
    "events",
    "integration.outbox",
    "event_id",
    {
        "event_id": TEXT,
        "topic": TEXT,
        "partition_key": TEXT,
        "event_type": TEXT,
        "schema_version": WHOLE,
        "payload": TEXT,
        "created_at": MOMENT,
    },
    people=("people",),
)
ORDERS = Table(
    "orders",
    "orders.orders",
    "id",
    {
        "id": TEXT,
        "merchant_id": TEXT,
        "intent": TEXT,
        "amount": WHOLE,
        "currency": TEXT,
        "status": TEXT,
        "discount_amount": WHOLE,
        "tip_amount": WHOLE,
        "prepaid_amount": WHOLE,
        "prepaid_kind": TEXT,
        "payment_link_id": TEXT,
        "invoice_id": TEXT,
        "subscription_charge_id": TEXT,
        "location_id": TEXT,
        "completed_at": MOMENT,
        "created_at": MOMENT,
    },
    changes=True,
)
PAYMENTS = Table(
    "payments",
    "payments.payments",
    "id",
    {
        "id": TEXT,
        "order_id": TEXT,
        "buyer_id": TEXT,
        "wallet_id": TEXT,
        "method": TEXT,
        "amount": WHOLE,
        "fee": WHOLE,
        "reward_amount": WHOLE,
        "currency": TEXT,
        "status": TEXT,
        "journal_id": TEXT,
        "created_at": MOMENT,
    },
    changes=True,
    people=("buyer_id", "wallet_id"),
)
REFUNDS = Table(
    "refunds",
    "payments.refunds",
    "id",
    {
        "id": TEXT,
        "payment_id": TEXT,
        "order_id": TEXT,
        "merchant_id": TEXT,
        "amount": WHOLE,
        "reward_amount": WHOLE,
        "currency": TEXT,
        "status": TEXT,
        "journal_id": TEXT,
        "completed_at": MOMENT,
        "created_at": MOMENT,
    },
    changes=True,
)
SHOPS = Table(
    "shops",
    "onboarding.merchants",
    "id",
    {"id": TEXT, "name": TEXT, "status": TEXT, "mode": TEXT, "time_zone": TEXT, "created_at": MOMENT},
    changes=True,
)

# Whose wallet it is. A payment from a wallet names only that.
WALLETS = Table(
    "wallets",
    "wallet.wallets",
    "id",
    {"id": TEXT, "owner_id": TEXT, "currency": TEXT, "created_at": MOMENT},
    changes=True,
    people=("owner_id",),
    only_about_them=True,
)

TABLES = [ACCOUNTS, JOURNALS, LINES, EVENTS, ORDERS, PAYMENTS, REFUNDS, SHOPS, WALLETS]
BY_NAME = {table.name: table for table in TABLES}
