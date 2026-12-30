"""The tables that hold money, with their keys, as the migrations made them."""

from tech import Diagram

ALT = (
    "Entity relationship diagram of the money tables in CockroachDB. An order has funding plans and payment attempts; a payment and a refund each point at a "
    "journal; a journal has postings that add up to zero; each posting belongs to a ledger account, which has one balance row and, for accounts without "
    "a lower limit, 16 shards. Each wallet has a ledger account, each payout a journal, the outbox and idempotency rows are saved in the same transactions, and every journal is sealed as an entry of a log that only grows."
)
W = 286
KEYS = {"PK": "watch", "FK": "sync", "UQ": "good"}


def draw(theme):
    d = Diagram(1290, 1100, theme, ALT)

    def table(x, y, schema, name, rows, ink):
        h = 38 + 24 * len(rows) + 8
        d.box(x, y, W, h, r=6, fill="paper", rim=ink, width=1.6)
        d.box(x, y, W, 34, r=6, fill=ink, rim=None)
        d.text(x + 12, y + 23, f"{schema}.{name}", 15.5, 600, "paper")
        for i, row in enumerate(rows):
            key, column, kind = row
            yy = y + 56 + i * 24
            if key:
                d.text(x + 12, yy, key, 13, 700, KEYS[key])
            d.text(x + 42, yy, column, 15, 500)
            d.text(x + W - 12, yy, kind, 14, 400, "faint", "end")
        return x, y, h

    def one_many(*points, one=False):
        """A line from one row to many, which end in a crow's foot, or to just one."""
        d.wires.append((points, None))
        path = f"M{points[0][0]} {points[0][1]}" + "".join(f"L{x} {y}" for x, y in points[1:])
        (ax, ay), (x, y) = points[-2:]
        dx, dy = (x > ax) - (x < ax), (y > ay) - (y < ay)
        foot = f"M{x - dx * 12} {y - dy * 12}L{x + dy * 7} {y + dx * 7}M{x - dx * 12} {y - dy * 12}L{x - dy * 7} {y - dx * 7}"
        if one:
            foot = f"M{x - dx * 8 + dy * 6} {y - dy * 8 + dx * 6}L{x - dx * 8 - dy * 6} {y - dy * 8 - dx * 6}"
        (bx, by), (cx, cy) = points[:2]
        ex, ey = (cx > bx) - (cx < bx), (cy > by) - (cy < by)
        bar = f"M{bx + ex * 8 + ey * 6} {by + ey * 8 + ex * 6}L{bx + ex * 8 - ey * 6} {by + ey * 8 - ex * 6}"
        d.add(f'<path d="{path}{foot}{bar}" fill="none" stroke="{d.ink("line")}" stroke-width="1.7" stroke-linejoin="round"/>')

    a, b, c = 40, 502, 964
    table(
        a, 40, "orders", "orders", [("PK", "id", "uuid"), ("FK", "merchant_id", "uuid"), (None, "amount, currency", "int8, string"), (None, "intent", "CAPTURE…"), (None, "status", "CREATED…")], "sync"
    )
    table(
        b,
        40,
        "payments",
        "payment_attempts",
        [("PK", "id", "uuid"), ("FK", "order_id", "uuid"), ("UQ", "stripe_payment_intent_id", ""), (None, "amount", "int8"), (None, "status", "PENDING…")],
        "sync",
    )
    table(
        c,
        40,
        "orders",
        "funding_plans",
        [("PK", "id", "uuid"), ("FK", "order_id, wallet_id", "uuid"), (None, "wallet_amount", "int8"), (None, "card_amount", "int8"), ("FK", "hold_journal_id", "uuid")],
        "sync",
    )
    table(a, 280, "payments", "payments", [("PK", "id", "uuid"), ("FK", "order_id", "uuid"), (None, "amount, fee", "int8"), (None, "method", "CARD…"), ("UQ", "journal_id", "uuid")], "sync")
    table(
        b,
        280,
        "ledger",
        "journals",
        [("PK", "id", "uuid"), (None, "kind", "string"), (None, "reference_type, _id", ""), ("FK", "reverses_journal_id", "uuid"), (None, "created_at", "timestamptz")],
        "data",
    )
    table(
        c,
        280,
        "ledger",
        "postings",
        [("PK", "id", "uuid"), ("FK", "journal_id", "uuid"), ("FK", "ledger_account_id", "uuid"), (None, "amount", "int8, signed"), (None, "currency", "string(3)")],
        "data",
    )
    table(
        a,
        520,
        "payments",
        "refunds",
        [("PK", "id", "uuid"), ("FK", "payment_id, order_id", "uuid"), (None, "amount, status", ""), ("UQ", "journal_id", "uuid"), ("UQ", "stripe_refund_id", "string")],
        "sync",
    )
    table(b, 520, "ledger", "balances", [("PK", "ledger_account_id", "uuid"), (None, "amount", "int8"), (None, "version", "int8")], "data")
    table(c, 520, "ledger", "ledger_accounts", [("PK", "id", "uuid"), ("UQ", "owner_type, owner_id,", ""), (None, "purpose, currency", ""), (None, "non_negative", "bool")], "data")
    table(a, 760, "funds", "payouts", [("PK", "id", "uuid"), ("FK", "merchant_id", "uuid"), (None, "amount, status", ""), ("UQ", "journal_id", "uuid"), ("UQ", "stripe_transfer_id", "string")], "sync")
    table(b, 712, "ledger", "balance_shards", [("PK", "ledger_account_id, shard", "0…15"), (None, "amount", "int8")], "data")
    table(c, 760, "wallet", "wallets", [("PK", "id", "uuid"), ("UQ", "owner_id, currency", ""), ("UQ", "ledger_account_id", "uuid"), (None, "status", "ACTIVE…")], "sync")
    d.box(b, 846, W, 118, r=6, fill="panel", rim="event", width=1.5, dash="6 4")
    table(c, 930, "ledger_log", "entries", [("PK", "log_id, idx", "place"), ("UQ", "journal_id", "uuid"), (None, "leaf, salt", "sha-256")], "good")
    d.text(b + 12, 872, "Saved in the same transaction", 15.5, 600, "event")
    for i, row in enumerate(["integration.outbox", "integration.idempotency_requests", "integration.emails"]):
        d.text(b + 12, 898 + i * 23, row, 15, 400, "soft")

    one_many((a + W, 110), (b, 110))
    one_many((a + 143, 206), (a + 143, 280))
    one_many((a + W, 160), (400, 160), (400, 22), (c + 143, 22), (c + 143, 40))
    one_many((b, 360), (a + W, 360), one=True)
    one_many((b + W, 360), (c, 360))
    one_many((a + 143, 446), (a + 143, 520))
    one_many((b + 40, 446), (b + 40, 484), (420, 484), (420, 600), (a + W, 600), one=True)
    one_many((c + 143, 520), (c + 143, 446))
    one_many((c, 580), (b + W, 580), one=True)
    one_many((c, 610), (876, 610), (876, 760), (b + W, 760))
    one_many((c + 143, 662), (c + 143, 760), one=True)
    one_many((b + 20, 446), (b + 20, 470), (406, 470), (406, 840), (a + W, 840), one=True)
    d.text((b + W + c) / 2, 342, "adds up to 0", 15, 600, "data", "middle")
    x = a
    for key, words in (("PK", "primary key"), ("FK", "points at another table"), ("UQ", "unique")):
        d.text(x, 1076, key, 14, 700, KEYS[key])
        x += 30 + d.text(x + 30, 1076, words, 15, 400, "soft") + 26
    d.text(c + W, 1076, "Money is a whole number of cents, always", 15, 500, "ink", "end")
    return d
