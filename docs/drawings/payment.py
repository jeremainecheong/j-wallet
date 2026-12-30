"""One card payment, from the button to the books."""

from kit import Drawing

ALT = (
    "One card payment in eight steps. The customer pays; edge_api passes the approval to core, which records the approval and a payment "
    "attempt in one transaction. edge_api starts a workflow. The orchestrator has stripe_bridge create the payment at Stripe with a key made "
    "from the attempt id. The answer goes back to core, which writes the journal, the payment, the order and an event in one transaction. "
    "Stripe's webhook about the same payment changes nothing the second time. The event becomes a signed webhook and a receipt."
)
LANES = [
    ("Customer", "UserRound", 110), ("edge_api", "Lock", 306), ("core", "Scale", 502),
    ("orchestrator", "Repeat", 698), ("stripe_bridge", "CreditCard", 894), ("Stripe", "Landmark", 1090),
]  # fmt: skip


def draw(theme):
    d = Drawing(1200, 1010, theme, ALT)
    x = {name: at for name, _, at in LANES}
    for name, icon, at in LANES:
        d.rule(at, 100, at, 860, "rim", 1.4, "3 6")
        main = name == "core"
        d.box(at - 82, 40, 164, 54, r=27, fill="solid" if main else "card", rim="solid_rim" if main else "rim", dash="6 5" if name == "Stripe" else None)
        w = d.measure(name, 17, 600) + 30
        d.icon(icon, at - w / 2, 56, 22, "on_solid" if main else "ink")
        d.text(at - w / 2 + 30, 73, name, 17, 600, "on_solid" if main else "ink")

    def say(number, start, end, y, words, detail=None, dash=None, reach=(0, 0)):
        a, b = x[start], x[end]
        way = 1 if b > a else -1
        d.arrow((a + way * (3 + reach[0]), y), (b - way * (3 + reach[1]), y), dash=dash, ink="soft")
        middle = (a + b) / 2
        d.note(middle, y - 18, words, 16, "ink", 600)
        if detail:
            d.note(middle, y + 18, detail, 14.5, "soft", 400)
        if number:
            d.step(a, y, number)

    def commit(y, title, rows):
        w, h = 372, 40 + 23 * len(rows)
        d.box(x["core"] - w / 2, y, w, h, r=14, fill="solid", rim="solid_rim")
        d.text(x["core"], y + 27, title, 16.5, 600, "on_solid", "middle")
        for i, row in enumerate(rows):
            d.text(x["core"], y + 51 + i * 23, row, 15.5, 400, "on_solid_soft", "middle")

    say(1, "Customer", "edge_api", 152, "Pay", "GraphQL")
    say(2, "edge_api", "core", 200, "Approve", "gRPC")
    commit(236, "One transaction", ["The order is APPROVED, the attempt is PENDING"])
    say(3, "edge_api", "orchestrator", 356, "Start the payment, once per attempt")
    say(4, "orchestrator", "stripe_bridge", 412, "Charge", "with retries")
    say(5, "stripe_bridge", "Stripe", 460, "Create, confirm", "key: the attempt id")
    say(None, "Stripe", "orchestrator", 532, "Succeeded, declined, or more to do")
    say(6, "orchestrator", "core", 588, "Apply")
    commit(620, "One transaction", ["Journal, payment, order COMPLETED,", "and the event that tells everybody else"])
    say(7, "core", "Customer", 750, "Paid", None)
    say(None, "Stripe", "core", 806, "Stripe's webhook says the same, perhaps twice: nothing changes", dash="5 5")

    d.box(40, 880, 1120, 88, r=16, fill="wash", rim=None)
    d.step(70, 924, 8)
    d.text(98, 917, "From the event, afterwards", 17, 600)
    d.text(98, 941, "None of it can hold up a payment", 15.5, 400, "soft")
    for at, icon, a, b in ((440, "Webhook", "A signed webhook", "to the shop's server"), (690, "Receipt", "A receipt", "to the customer"), (930, "Bell", "A notification", "to whoever asked for it")):
        d.icon(icon, at, 908, 30)
        d.text(at + 44, 917, a, 16.5, 600)
        d.text(at + 44, 941, b, 15.5, 400, "soft")
    return d
