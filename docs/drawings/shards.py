"""Why a busy shop does not become one long queue."""

from tech import Diagram

ALT = (
    "Hot accounts. Before, every payment to one busy shop waited for the same balance row, so payments ran one at a time: 60 a second. Now an account without a minimum balance, such as our "
    "fees or a shop's pending money, is sharded over 16 rows. Each payment updates one of them at random, and the balance is the sum: 94 payments a second. Accounts that may not go negative, "
    "such as a wallet, keep one row, locked while it is checked."
)


def draw(theme):
    d = Diagram(1290, 684, theme, ALT)
    # Before
    d.group(30, 34, 400, 420, "Single row: contention", "bad", glyph="Clock")
    for i, y in enumerate((130, 230, 330)):
        node = d.node(90, y, None, "", glyph="CreditCard", size=52)
        d.wire(node.R, (190, y), (190, 230), (280, 230), ink="bad") if y != 230 else d.wire(node.R, (280, 230), ink="bad")
    d.text(90, 388, "payments", 15.5, 500, "soft", "middle")
    d.box(286, 200, 118, 60, r=6, fill="panel", rim="bad", width=2)
    d.text(345, 226, "shop pending", 15, 600, "ink", "middle")
    d.text(345, 247, "$ 48,210.55", 15, 400, "soft", "middle", tabular=True)
    d.text(345, 290, "each waits for", 15, 400, "soft", "middle")
    d.text(345, 310, "the one before", 15, 400, "soft", "middle")
    w = d.text(56, 432, "60", 30, 700, "bad", tabular=True)
    d.text(66 + w, 432, "payments a second at one shop", 15.5, 400, "soft")
    # Now
    d.group(454, 34, 806, 420, "Sharded: 16 rows for each account without a minimum balance", "good", glyph="Layers")
    db = "cockroach"
    d.group(706, 82, 300, 316, "ledger.balance_shards", "data", db)
    for i in range(16):
        c, r = i % 4, i // 4
        x, y = 724 + c * 67, 130 + r * 50
        hit = i in (4, 1, 14)
        d.box(x, y, 58, 40, r=5, fill="data" if hit else "panel", rim="data", width=1.3)
        d.text(x + 29, y + 26, str(i), 16, 600, "paper" if hit else "soft", "middle", tabular=True)
    d.text(856, 356, "(ledger_account_id, shard, amount)", 14.5, 400, "soft", "middle")
    d.text(856, 378, "each payment updates one at random", 14.5, 400, "soft", "middle")
    for y, end in ((130, (786, 122)), (230, (720, 200)), (330, (853, 336))):
        node = d.node(520, y, None, "", glyph="CreditCard", size=52)
        d.wire(node.R, (698, y), ink="good", label="+ $4.80", at=(622, y))
    d.text(520, 388, "payments", 15.5, 500, "soft", "middle")
    d.wire((1012, 230), (1064, 230), ink="data", label="SUM", at=(1036, 208), size=14.5)
    d.box(1070, 188, 168, 84, r=6, fill="panel", rim="data", width=1.6)
    d.text(1154, 216, "Balance", 16.5, 600, "ink", "middle")
    d.text(1154, 238, "balances.amount", 14.5, 400, "soft", "middle")
    d.text(1154, 258, "+ all 16 shards", 14.5, 400, "soft", "middle")
    w = d.text(480, 432, "94", 30, 700, "good", tabular=True)
    d.text(490 + w, 432, "payments a second; 99th percentile 503 ms instead of 1,593 ms", 15.5, 400, "soft")
    # Which is which
    d.panel(
        30,
        478,
        400,
        172,
        "Sharded over 16 rows",
        ["Accounts checked only in total:", "our own fee account,", "shops' pending balances.", "Adding needs no lock on the others,", "so payments run in parallel."],
        15.5,
    )
    d.panel(
        454,
        478,
        392,
        172,
        "Single row",
        [
            "Accounts that may not go negative: wallets, and",
            "a shop's available, held and reserve balances.",
            "SELECT … FOR UPDATE, always in ID order,",
            "which prevents double spending",
            "and deadlocks.",
        ],
        15.5,
    )
    d.panel(
        868,
        478,
        392,
        172,
        "Single-statement write",
        [
            "A journal, its postings and its balance",
            "changes are written in a single CTE: one",
            "round trip, so locks are held briefly.",
            "An hourly job sums all postings",
            "and compares them with the balances.",
        ],
        15.5,
    )
    d.key(("bad", None, "waits for the row lock"), ("good", None, "runs in parallel"), ("data", None, "sum of the shards"))
    return d
