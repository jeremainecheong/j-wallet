"""One database over three regions: any one of them can be lost."""

from tech import Diagram

ALT = (
    "One CockroachDB database over three regions: Singapore, Kuala Lumpur and Jakarta, 8, 17 and 26 milliseconds apart there and back. Each has a copy of "
    "core and two database servers. Every row has five copies: two in Singapore, two in Kuala Lumpur, one in Jakarta, and a commit needs three, so it has "
    "always left the region where it was made. A load balancer sends customers to the region that leads the ledger, Singapore. If it is lost, Kuala Lumpur "
    "leads and customers go there. The regions are simulated on one machine."
)


def draw(theme):
    d = Diagram(1290, 730, theme, ALT)
    user = d.node(84, 330, None, "Customers", glyph="Users")
    front = d.node(240, 330, None, "Load balancer", ["asks each region", "every second"], glyph="Repeat")
    places = {}
    for name, short, x, y, role, copies in (
        ("Singapore", "sg", 372, 40, "leads the ledger", "2 of the 5 copies"),
        ("Kuala Lumpur", "kl", 372, 392, "leads if Singapore is lost", "2 of the 5 copies"),
        ("Jakarta", "jkt", 880, 216, "the deciding vote", "1 of the 5 copies"),
    ):
        d.group(x, y, 376, 250, name, "app", glyph="MapPin")
        core = d.node(x + 72, y + 118, "ruby", "core", size=60)
        first = d.node(x + 200, y + 118, "cockroach", "server 1", size=60, rim="data")
        second = d.node(x + 308, y + 118, "cockroach", "server 2", size=60, rim="data")
        d.wire(core.R, first.L, ink="sync")
        d.text(x + 24, y + 205, role, 16.5, 600, "ink")
        d.text(x + 24, y + 228, copies, 15, 400, "soft")
        places[short] = (x, y, core)
    d.wire(user.R, front.L, ink="sync")
    d.wire(front.R, (322, 330), (322, places["sg"][1] + 118), places["sg"][2].L, ink="sync")
    d.wire(front.R, (322, 330), (322, places["kl"][1] + 118), places["kl"][2].L, ink="sync", dash="5 5")
    d.wire((560, 290), (560, 392), ink="data", both=True, label="8 ms", at=(560, 341))
    d.wire((748, 165), (1068, 165), (1068, 216), ink="data", both=True, label="17 ms", at=(900, 165))
    d.wire((748, 517), (1068, 517), (1068, 466), ink="data", both=True, label="26 ms", at=(900, 517))
    d.legend(40, 690, ("sync", None, "request"), ("sync", "5 5", "when Singapore is lost"), ("data", None, "replication, there and back"))
    d.text(1256, 695, "A commit needs 3 of 5 copies, so it is always in two regions", 15, 400, "soft", "end")
    return d
