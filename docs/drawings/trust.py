"""Who has to prove what, and where."""

from tech import Diagram

ALT = (
    "Trust boundaries. From the internet, customers sign in with an emailed code or a passkey, shops' teams with a code and a role, staff with a password and an authenticator code, a shop's "
    "server with an API key, and Stripe with a signature. Only web, edge_api and the webhook receiver are public. Behind them, every service has its own token for core with an allowlist of "
    "calls, and its own database user. Python services have read-only access to the ledger. Personal names and secrets are encrypted with keys kept outside the database. Card numbers stay at "
    "Stripe."
)


def draw(theme):
    d = Diagram(1290, 812, theme, ALT)
    d.group(26, 34, 318, 560, "Internet: untrusted", "bad", glyph="Users", dash="7 5")
    who = [
        ("UserRound", "Customer", ["emailed code or passkey"]),
        ("Store", "Shop's team", ["emailed code, then a role"]),
        ("Eye", "Staff", ["password, authenticator"]),
        ("Monitor", "Shop's server", ["API key, kept as a hash"]),
        (None, "Stripe", ["signed webhooks"]),
    ]
    at = {}
    for i, (glyph, name, rows) in enumerate(who):
        at[name] = d.node(72, 122 + i * 100, None if glyph else "stripe", name, rows, glyph=glyph, side=True, size=54, title_size=17)
    d.group(400, 34, 250, 560, "Public services", "watch", glyph="Lock", dash="7 5")
    web = d.node(525, 160, "nextjs", "web", ["session in an httpOnly", "cookie, hidden from scripts"])
    edge = d.node(525, 350, "rails", "edge_api", ["authentication, authorization,", "rate limits by key and IP"])
    hook = d.node(525, 522, "ruby", "stripe_bridge", badge="stripe")
    d.group(706, 34, 558, 560, "Private network: one token per service, one database user per service", "good", glyph="ShieldCheck", dash="7 5")
    core = d.node(840, 190, "ruby", "core", ["checks the caller's token", "against an allowlist,", "and runs fraud checks"], size=76, rim="app")
    db = d.node(1130, 190, "cockroach", "CockroachDB", ["ledger lines cannot be", "changed or deleted"], size=76, rim="data")
    orchestrator = d.node(840, 466, "ruby", "orchestrator", ["cannot start", "a payment"], badge="temporal")
    py = d.node(1130, 466, "python", "recon, monitor", ["read only,", "no core token"])
    for i, name in enumerate(("Customer", "Shop's team", "Staff")):
        y = at[name].y
        d.wire((350, y), (376, y), (376, 160), web.L, ink="sync")
    d.wire((350, 422), (376, 422), (376, 350), edge.L, ink="sync")
    d.wire((350, 522), hook.L, ink="outside")
    d.wire(web.B, edge.T, ink="sync")
    d.wire(edge.R, (680, 350), (680, 190), core.L, ink="sync")
    d.text(742, 176, "token", 14.5, 500, "sync", "middle")
    d.wire(core.R, db.L, ink="sync", label="ruby_core", at=(985, 190))
    d.wire(hook.R, (690, 522), (690, 466), orchestrator.L, ink="outside")
    d.wire(orchestrator.T, core.B, ink="sync", label="token", at=(840, 384))
    d.wire(py.T, db.B, ink="watch", dash="6 4", label="SELECT only", at=(1130, 352))
    cards = [
        ("Key", "Encrypted fields", ["Names, authenticator and webhook secrets;", "keys are stored outside the database"]),
        ("CreditCard", "Never stored", ["Card numbers and identity documents", "stay at Stripe"]),
        ("BookOpen", "Audit log", ["Every sign-in, search and refusal by staff,", "append-only"]),
        ("Layers", "Tamper-evident ledger", ["Every entry goes into a signed log, so", "changes to past entries are detected"]),
        ("Search", "Outgoing calls", ["Webhooks go to public https addresses,", "checked after DNS resolution"]),
    ]
    for i, (glyph, name, rows) in enumerate(cards):
        x = 26 + i * 249.6
        d.panel(x, 622, 239, 164)
        d.icon(glyph, x + 16, 640, 26)
        d.text(x + 54, 659, name, 17, 600)
        words = " ".join(rows).split()
        line, out = "", []
        for word in words:
            if d.measure(f"{line} {word}", 15.5, 400) > 207:
                out.append(line)
                line = word
            else:
                line = f"{line} {word}".strip()
        for j, row in enumerate([*out, line]):
            d.text(x + 16, 694 + j * 23, row, 15.5, 400, "soft")
    d.key(("sync", None, "request"), ("outside", None, "Stripe events"), ("watch", "6 4", "read only"))
    return d
