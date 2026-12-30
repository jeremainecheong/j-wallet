"""The tables that hold money, and how they point at each other."""

from kit import Drawing

ALT = (
    "The money tables. An order has funding plans and payment attempts; a captured attempt becomes a payment; payments and refunds each point at a "
    "journal; a journal has postings that add up to zero; each posting belongs to a ledger account, which has a balance. Wallets and shops own "
    "ledger accounts, and a payout claims the postings it pays out."
)
W, H, X, Y = 332, 150, (40, 434, 828), (40, 240, 440, 640)


def draw(theme):
    d = Drawing(1200, 830, theme, ALT)

    def table(c, r, schema, name, rows, main=False):
        x, y = X[c], Y[r]
        d.box(x, y, W, H, fill="solid" if main else "card", rim="solid_rim" if main else "rim")
        w = d.text(x + 20, y + 35, schema + ".", 18, 400, "on_solid_soft" if main else "faint")
        d.text(x + 20 + w, y + 35, name, 18, 600, "on_solid" if main else "ink")
        d.lines(x + 20, y + 67, rows, 15.5, 1.55, ink="on_solid_soft" if main else "soft")

    mid = [x + W / 2 for x in X]
    a, b = Y[0] + H / 2, Y[1] + H / 2
    d.arrow((X[0] + W, a), (X[1], a))
    d.arrow((X[1] + W, a), (X[2], a))
    d.arrow((mid[0], Y[0] + H), (mid[0], Y[1]))
    d.arrow((mid[2], Y[0] + H), (mid[2], Y[1]))
    d.arrow((X[2] + 60, Y[0] + H), (X[2] + 60, 215), (mid[1], 215), (mid[1], Y[1]))
    d.arrow((X[1] + W, b), (X[2], b))
    d.arrow((mid[2], Y[1] + H), (mid[2], Y[2]))
    c = Y[2] + H / 2
    d.arrow((X[2], c), (X[1] + W, c))
    d.arrow((X[0] + W, c), (X[1], c))
    d.arrow((mid[1], Y[2] + H), (mid[1], Y[3]))
    d.arrow((X[0] + 260, Y[3]), (X[0] + 260, 615), (X[1] + 60, 615), (X[1] + 60, Y[2] + H))
    d.arrow((mid[2], Y[3]), (mid[2], Y[2] + H))
    d.note(mid[2], 415, "adds up to zero")
    d.note(mid[2], 615, "claims")

    table(0, 0, "orders", "orders", ["amount, currency, intent", "CREATED, APPROVED,", "COMPLETED or VOIDED"])
    table(1, 0, "payments", "payment_attempts", ["one Stripe PaymentIntent", "PENDING to CAPTURED, or", "DECLINED, FAILED, UNKNOWN"])
    table(2, 0, "payments", "payments", ["what was paid, and the fee", "method: card, wallet, reward", "or prepaid money"])
    table(0, 1, "orders", "funding_plans", ["how the customer chose to pay", "wallet_amount", "card_amount"])
    table(1, 1, "payments", "refunds", ["amount, status, reason", "one journal when it starts,", "one if it fails"])
    table(2, 1, "ledger", "journals", ["kind: card_capture, p2p_transfer", "reference: what it is about", "never changed"], main=True)
    table(0, 2, "wallet", "wallets", ["owner_id, currency", "ACTIVE, FROZEN or CLOSED"])
    table(1, 2, "ledger", "ledger_accounts", ["owner: a wallet, a shop, us", "purpose: available, pending, …", "may it go below zero?"], main=True)
    table(2, 2, "ledger", "postings", ["one account, one signed amount", "in cents", "never changed"], main=True)
    table(0, 3, "onboarding", "merchants", ["name, status", "the fees in force"])
    table(1, 3, "ledger", "balances", ["the sum of the postings,", "kept up to date in the same", "transaction"], main=True)
    table(2, 3, "funds", "payouts", ["amount, fee, method", "PENDING, TRANSFERRED, PAID,", "FAILED or RELEASED"])
    return d
