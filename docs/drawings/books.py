"""A $50.00 sale, line by line through the ledger until it is in the shop's bank."""

from tech import Diagram as Drawing

COLUMNS = ["Stripe,\npending", "Stripe,\navailable", "At the\nshop's Stripe", "Stripe's\nfees", "Our\nfees", "Pending", "Available", "On its\nway"]
# kind of journal, what happened, {column: cents}. The fee is the Starter plan's 3.3% + 30 cents; Stripe's is 2.9% + 30 cents.
ROWS = [
    ("card_capture", "The customer pays $50.00", {0: -5000, 4: 195, 5: 4805}),
    ("stripe_settlement", "Stripe hands it over", {0: 5000, 1: -4825, 3: -175}),
    ("funds_release", "It is the shop's to use", {5: -4805, 6: 4805}),
    ("payout_initiated", "The payout starts", {6: -4805, 7: 4805}),
    ("payout_transferred", "It leaves our account", {1: 4805, 2: -4805}),
    ("payout_paid", "It is in the shop's bank", {2: 4805, 7: -4805}),
]
ALT = (
    "A fifty dollar sale as six journals: card_capture, stripe_settlement, funds_release, payout_initiated, payout_transferred and "
    "payout_paid. Each row adds up to zero. At the end every account the money passed through is back at zero, the shop's bank has $48.05, and "
    "the platform has earned $1.95 and paid Stripe $1.75, so 20 cents are left."
)


def money(cents):
    return f"{'−' if cents < 0 else '+'}{abs(cents) / 100:.2f}"


def draw(theme):
    assert all(sum(row.values()) == 0 for _, _, row in ROWS)
    left, top, col, row = 334, 176, 103, 74
    d = Drawing(1200, top + row * 6 + 84, theme, ALT)
    at = [left + col * (i + 0.5) + (10 if i > 4 else 0) for i in range(8)]
    right = at[7] + col / 2

    d.label(left + 6, 58, "The platform")
    d.label(at[5] - col / 2 + 8, 58, "The shop")
    d.rule(left + 6, 72, at[4] + col / 2 - 8, 72, "ink", 1.8)
    d.rule(at[5] - col / 2 + 8, 72, right, 72, "ink", 1.8)
    for x, name in zip(at, COLUMNS):
        for i, part in enumerate(name.split("\n")):
            d.text(x + 44, 104 + i * 21, part, 15.5, 500, "soft", "end")
    d.text(40, 104, "A $50.00 sale", 25, 700)
    d.text(40, 132, "Every row adds up to zero", 16.5, 400, "soft")

    for i, (kind, what, cells) in enumerate(ROWS):
        y = top + i * row
        d.rule(40, y - 22, right, y - 22, "edge")
        d.step(54, y + 15, i + 1)
        d.text(80, y + 10, what, 17.5, 600)
        d.text(80, y + 33, kind, 15, 400, "faint")
        for c, cents in cells.items():
            d.box(at[c] - 46, y - 4, 97, 38, r=19, fill="sync" if cents > 0 else "wash", rim=None)
            d.text(at[c] + 38, y + 21, money(cents), 17.5, 600, "paper" if cents > 0 else "ink", "end", tabular=True)

    y = top + 6 * row
    d.rule(40, y - 22, right, y - 22, "ink", 1.8)
    d.text(80, y + 16, "What is left", 17.5, 600)
    d.text(80, y + 39, "20 cents, and $48.05 in the shop's bank", 15, 400, "soft")
    for c, x in enumerate(at):
        cents = sum(cells.get(c, 0) for _, _, cells in ROWS)
        d.text(x + 38, y + 21, money(cents) if cents else "0.00", 17.5, 600 if cents else 400, "ink" if cents else "faint", "end", tabular=True)
    return d
