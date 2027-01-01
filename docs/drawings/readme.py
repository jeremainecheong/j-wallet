"""The README's own diagrams. Each says one thing, in words big enough for a phone; the docs pages have the detailed ones."""

import itertools

from kit import HEAD, n
from speed import SHOWN, numbers
from tech import Diagram

W = 800
TILE = 78


class Big(Diagram):
    """800 wide instead of 1290, so the same words come out more than half as large again."""

    def part(self, x, y, logo, title, sub=(), **kw):
        return self.node(x, y, logo, title, sub, **{"size": TILE, "title_size": 21, "sub_size": 18, **kw})

    def area(self, x, y, w, h, title=None, ink="app", strong=False):
        """A soft field of colour that holds things together."""
        self.add(f'<rect x="{n(x)}" y="{n(y)}" width="{n(w)}" height="{n(h)}" rx="20" fill="{self.ink(ink)}" fill-opacity="{0.13 if strong else 0.075}"/>')
        if title:
            self.text(x + 24, y + 38, title, 21, HEAD, ink)

    def go(self, *points, ink="sync", flow=2, step=None, **kw):
        """A connection, with something travelling along it. People who ask their device for less motion see only the line."""
        label = {key: kw.pop(key) for key in ("label", "at") if key in kw}
        self.wire(*points, ink=ink, width=2.6, size=18, **kw)
        length = sum(abs(a[0] - b[0]) + abs(a[1] - b[1]) for a, b in itertools.pairwise(points))
        path = "M" + "L".join(f"{n(x)} {n(y)}" for x, y in points)
        seconds = max(length / 75, 1.4)
        for i in range(flow):
            timing = f'dur="{seconds:.2f}s" begin="{-seconds * i / flow:.2f}s" repeatCount="indefinite"'
            self.add(
                f'<circle class="flow" r="5" fill="{self.ink(ink)}" stroke="{self.ink("paper")}" stroke-width="2"><animateMotion path="{path}" {timing}/>'
                f'<animate attributeName="opacity" values="0;1;1;0" keyTimes="0;.15;.85;1" {timing}/></circle>'
            )
        if label:
            self.words_on(points, ink=ink, size=18, **label)
        if step:
            value, x, y = step
            self.number(x, y, value, r=15)

    def figure(self, x, y, value, words, ink="ink", size=38):
        self.text(x, y, value, size, HEAD, ink, "middle", tabular=True)
        for i, row in enumerate([words] if isinstance(words, str) else words):
            self.text(x, y + 29 + i * 23, row, 18, 400, "soft", "middle")

    def pill(self, x, y, text, ink, size=18):
        w = self.measure(text, size, 600) + 32
        self.box(x - w / 2, y - 18, w, 36, r=18, fill=ink, rim=None)
        self.text(x, y + size * 0.35, text, size, 600, "paper", "middle")

    def svg(self):
        return super().svg().replace("<defs>", "<defs><style>@media (prefers-reduced-motion:reduce){.flow{display:none}}</style>", 1)


SYSTEM = (
    "How jwallet works, in six steps. 1: customers and shops use the Next.js website. 2: the website, like a shop's own server, calls the API on Rails. 3: the API calls core, in Ruby, the "
    "only service that moves money. 4: core commits to the ledger in CockroachDB. 5: the API starts Temporal workflows, which call Stripe and report to core. 6: committed events go to "
    "Kafka, and from there to webhooks and emails, to ClickHouse for reports and to Flink for fraud detection."
)


def system(theme):
    d = Big(W, 980, theme, SYSTEM)
    d.area(24, 196, 752, 560)
    server = d.part(140, 74, None, "Shop's server", glyph="Monitor")
    customers = d.part(400, 74, None, "Customers", glyph="Phone")
    shops = d.part(660, 74, None, "Shops", glyph="Store")
    api = d.part(270, 266, "rails", "API", "Rails")
    web = d.part(530, 266, "nextjs", "Website", "Next.js")
    temporal = d.part(140, 484, "temporal", "Workflows", "Temporal")
    core = d.part(400, 484, "ruby", "Core", "moves the money", size=104, rim="app", title_size=24)
    ledger = d.part(660, 484, "cockroach", "Ledger", "CockroachDB", rim="data")
    stripe = d.part(140, 690, "stripe", "Stripe", side=True)
    kafka = d.part(660, 690, "kafka", "")
    d.text(602, 697, "Events", 21, 600, "ink", "end")
    d.text(602, 720, "Kafka", 18, 400, "soft", "end")
    d.go(server.B, (140, 178), (270, 178), api.T, flow=1, label="REST", at=(205, 178))
    d.go(customers.B, (400, 178), (510, 178), (510, web.T[1]), flow=1, label="HTTPS", at=(452, 178))
    d.go(shops.B, (660, 178), (550, 178), (550, web.T[1]), flow=1, step=(1, 605, 178))
    d.go(web.L, api.R, flow=1, label="GraphQL", at=(400, 240), step=(2, 400, 266))
    d.go((290, api.B[1]), (290, 396), (400, 396), core.T, flow=1, label="gRPC", at=(345, 420), step=(3, 345, 396))
    d.go((250, api.B[1]), (250, 396), (140, 396), temporal.T, flow=1, label="start", at=(195, 420), step=(5, 195, 396))
    d.go(core.R, ledger.L, label="SQL", at=(530, 458), step=(4, 530, 484))
    d.go(temporal.R, core.L, flow=1, label="gRPC", at=(264, 462))
    d.go(temporal.B, stripe.T, ink="outside", flow=1, both=True, label="HTTPS")
    d.go(ledger.B, kafka.T, ink="event", flow=1, step=(6, 660, 606))
    d.text(640, 612, "changefeed", 18, 500, "event", "end")
    for i, (x, logo, name, sub) in enumerate(((140, "ruby", "Webhooks, email", "to shops and customers"), (400, "clickhouse", "Reports", "ClickHouse"), (660, "flink", "Fraud detection", "Flink"))):
        part = d.part(x, 872, logo, name, sub)
        d.go(kafka.B if i == 2 else (660, 788), *([] if i == 2 else [(x, 788)]), part.T, ink="event", flow=1 + (i == 0))
    d.key(("sync", None, "request"), ("event", None, "event"), ("outside", None, "external"), ("step", None, "step"), size=18, left=36)
    return d


STACK_GROUPS = [
    ("Website and APIs", "sync", [("nextjs", "Next.js"), ("typescript", "TypeScript"), ("tailwind", "Tailwind"), ("graphql", "GraphQL"), ("grpc", "gRPC")]),
    ("Services", "app", [("ruby", "Ruby"), ("rails", "Rails"), ("python", "Python"), ("temporal", "Temporal"), ("cedar", "Cedar")]),
    ("Data and events", "data", [("cockroach", "CockroachDB"), ("kafka", "Kafka"), ("redis", "Redis"), ("postgres", "Postgres"), ("apicurio", "Apicurio")]),
    ("Analytics", "data", [("clickhouse", "ClickHouse"), ("flink", "Flink"), ("spark", "Spark"), ("iceberg", "Iceberg"), ("seaweedfs", "SeaweedFS")]),
    ("Observability", "watch", [("opentelemetry", "OpenTelemetry"), ("prometheus", "Prometheus"), ("grafana", "Grafana"), ("loki", "Loki"), ("tempo", "Tempo"), ("pyroscope", "Pyroscope")]),
    ("Kubernetes", "cluster", [("kubernetes", "Kubernetes"), ("istio", "Istio"), ("vault", "Vault"), ("keda", "KEDA"), ("argo", "Argo Rollouts"), ("k3s", "k3s")]),
    ("Hosting", "box", [("docker", "Docker"), ("oci", "Oracle Cloud"), ("aws-cloud", "AWS"), ("opentofu", "OpenTofu")]),
    ("Integrations", "good", [("stripe", "Stripe"), ("resend", "Resend"), ("woocommerce", "WooCommerce"), ("xero", "Xero"), ("quickbooks", "QuickBooks")]),
]
STACK = "What jwallet is built with. " + " ".join(f"{title}: {', '.join(name for _, name in parts)}." for title, _, parts in STACK_GROUPS)


def stack(theme):
    d = Big(W, 24 + 4 * 286, theme, STACK)
    for i, (title, ink, parts) in enumerate(STACK_GROUPS):
        x, y = 24 + (i % 2) * 384, 24 + (i // 2) * 284
        d.area(x, y, 368, 268, title, ink)
        for j, (logo, name) in enumerate(parts):
            d.node(x + 66 + (j % 3) * 118, y + 92 + (j // 3) * 104, logo, name, size=60, title_size=16)
    return d


SALE, FEE, STRIPE = 5000, 195, 175  # cents; books.py has every entry
BOOKS = (
    "A fifty dollar sale in the ledger. The entry has three lines that sum to zero: minus 50.00 owed by Stripe, plus 48.05 pending for the shop, and plus 1.95 as jwallet's fee. "
    "The shop's 48.05 then moves from pending to available, to on its way, to the shop's bank, with one balanced entry for each step."
)


def money(cents):
    return f"{'−' if cents < 0 else '+'}${abs(cents) / 100:.2f}" if cents else "$0.00"


def books(theme):
    shop = SALE - FEE
    d = Big(W, 560, theme, BOOKS)
    d.area(24, 24, 752, 290)
    d.text(52, 70, "A customer pays $50.00", 25, HEAD)
    d.text(748, 70, "one ledger entry", 18, 400, "soft", "end")
    for i, (who, cents) in enumerate((("Owed by Stripe", -SALE), ("Shop, pending", shop), ("jwallet's fee", FEE))):
        y = 122 + i * 44
        d.text(52, y, who, 21, 400)
        d.text(748, y, money(cents), 23, 600, "ink" if cents < 0 else "good", "end", tabular=True)
    assert shop + FEE - SALE == 0
    d.rule(52, 236, 748, 236, "ink", 2)
    d.text(52, 276, "Sum", 21, 600)
    d.text(748, 276, money(0), 23, 700, "ink", "end", tabular=True)

    d.text(52, 366, f"The shop's ${shop / 100:.2f} on its way to the bank", 21, HEAD)
    places = [(112, "Clock", "Pending"), (304, "Wallet", "Available"), (496, "Send", "On its way"), (688, "Landmark", "Shop's bank")]
    parts = [d.part(x, 436, None, name, glyph=glyph, rim="good" if i == 3 else "tile_rim") for i, (x, glyph, name) in enumerate(places)]
    for a, b in itertools.pairwise(parts):
        d.go(a.R, b.L, ink="good", flow=1)
    d.text(400, 534, "Every step is another entry that sums to zero", 18, 400, "soft", "middle")
    d.key(("good", None, "a balanced ledger entry"), size=18, left=36)
    return d


PROVING = (
    "Two kinds of correctness checks. Model checking covers the design: every possible order of events, up to 2,419,427 states in one model, with no rule broken. Fault injection covers the "
    "running system: 24 clients move money through core and CockroachDB while servers are killed, frozen and isolated, 65 faults in all. A checker replays the 5,525 confirmed operations and "
    "finds 0 errors. All bugs planted to test the checks were found."
)


def proving(theme):
    d = Big(W, 620, theme, PROVING)
    d.area(24, 24, 300, 496, "Model checking", "data")
    d.text(48, 88, "the design", 18, 400, "soft")
    levels = [[(174, 138)], [(104, 206), (174, 206), (244, 206)], [(72, 274), (140, 274), (208, 274), (276, 274)], [(104, 342), (174, 342), (244, 342)]]
    for upper, lower in itertools.pairwise(levels):
        for a in upper:
            for b in lower:
                if abs(a[0] - b[0]) < 75:
                    d.rule(*a, *b, "data", 1.8)
    for x, y in itertools.chain(*levels):
        d.box(x - 12, y - 12, 24, 24, r=12, fill="data", rim="paper", width=3)
    d.figure(174, 430, "2,419,427", ["states in one model,", "no rule broken"])
    d.area(340, 24, 436, 496, "Fault injection", "bad")
    d.text(364, 88, "the running system", 18, 400, "soft")
    clients = d.part(406, 176, None, "24 clients", glyph="Users", size=70)
    core = d.part(558, 176, "ruby", "core", size=70)
    db = d.part(706, 176, "cockroach", "database", size=70)
    d.go(clients.R, core.L)
    d.go(core.R, db.L)
    for part in (core, db):
        d.box(part.x + 18, part.y - 52, 34, 34, r=17, fill="bad", rim="paper", width=3)
        d.icon("X", part.x + 25, part.y - 45, 20, "paper")
    checker = d.part(558, 312, "python", "Checker", size=70, rim="watch")
    d.go(clients.B, (406, 312), checker.L, ink="watch", flow=1, label="history", at=(460, 312))
    d.go(db.B, (706, 312), checker.R, ink="watch", flow=1, label="ledger", at=(656, 312))
    d.figure(416, 430, "65", ["faults", "injected"])
    d.figure(558, 430, "5,525", ["operations", "confirmed"])
    d.figure(706, 430, "0", "errors", "good")
    d.icon("ShieldCheck", 128, 552, 28, "good")
    d.text(168, 574, "Every bug we planted to test the checks was found", 21, 600)
    d.key(("sync", None, "payment"), ("watch", None, "log to check"), ("killed", None, "injected fault"), size=18, left=36)
    return d


BEFORE, NOW = 108, 754
TOGETHER = (
    "Group commit. Before, each payment had its own transaction, at most 108 payments a second. Now all waiting payments share one transaction, at most 754 payments a second on the same "
    "4-core machine, about seven times as many."
)


def together(theme):
    d = Big(W, 628, theme, TOGETHER)

    def card(x, y, ink):
        d.box(x, y, 46, 46, r=10, fill=ink, rim=None)
        d.icon("CreditCard", x + 9, y + 9, 28, "paper")

    d.area(24, 24, 368, 340, "Before", "bad")
    d.text(48, 88, "one commit per payment", 18, 400, "soft")
    db = d.part(326, 214, "cockroach", "", rim="data")
    for y in (136, 214, 292):
        card(54, y - 23, "faint")
        d.go((108, y), *((db.L,) if y == 214 else ((326, y), (326, 214 + (43 if y > 214 else -43)))), ink="bad", flow=1)
    d.area(408, 24, 368, 340, "After", "good")
    d.text(432, 88, "one commit per group", 18, 400, "soft")
    d.box(434, 118, 176, 176, r=16, fill="paper", rim="good", width=2)
    for i in range(9):
        card(445 + (i % 3) * 54, 129 + (i // 3) * 54, "good")
    db = d.part(710, 206, "cockroach", "", rim="data")
    d.go((614, 206), db.L, ink="good", flow=1)
    d.text(522, 328, "commits together", 18, 500, "good", "middle")
    d.text(36, 418, "Payments per second", 21, HEAD)
    d.text(764, 418, "one 4-core machine", 18, 400, "soft", "end")
    for y, value, ink in ((442, BEFORE, "faint"), (530, NOW, "good")):
        w = value / NOW * 560
        d.box(36, y, w, 68, r=12, fill=ink, rim=None)
        d.text(36 + w + 20, y + 47, str(value), 40, HEAD, ink if ink == "good" else "ink", tabular=True)
    d.key(("bad", None, "one commit per payment"), ("good", None, "one commit per group"), size=18, left=36)
    return d


PARTS = [
    ("ruby", "core"), ("rails", "API"), ("cockroach", "CockroachDB"), ("redis", "Redis"), ("kafka", "Kafka"), ("temporal", "Temporal"), ("postgres", "Postgres"),
    ("clickhouse", "ClickHouse"), ("flink", "Flink"), ("spark", "Spark"), ("seaweedfs", "SeaweedFS"), ("apicurio", "Apicurio"), ("vault", "Vault"), ("istio", "Istio"),
    ("istio", "node proxy"), ("keda", "KEDA"), ("argo", "Argo"), ("grafana", "monitoring"), ("ruby", "workers"),
]  # fmt: skip
EVERYTHING = (
    "The 19 components that were killed one after another, one every 25 seconds, while customers paid: " + ", ".join(name for _, name in PARTS) + ". In each of two runs all 7,810 requests were "
    "answered, 97.6 and 96.1 percent of them on the first try, and 0 of 2,329 confirmed transactions were lost."
)


def everything(theme):
    d = Big(W, 740, theme, EVERYTHING)
    d.area(24, 24, 752, 588, "One component killed every 25 seconds", "bad")
    for i, (logo, name) in enumerate(PARTS):
        row, place = divmod(i, 5)
        x, y = 104 + place * 148 + (74 if row == 3 else 0), 124 + row * 132
        d.node(x, y, logo, name, size=70, title_size=18.5)
        d.box(x + 18, y - 50, 32, 32, r=16, fill="bad", rim="paper", width=3)
        d.icon("X", x + 25, y - 43, 18, "paper")
    d.figure(150, 672, "7,810", "of 7,810 answered")
    d.figure(400, 672, "97.6%", "and 96.1% on the first try")
    d.figure(650, 672, "0", "of 2,329 transactions lost", "good")
    d.key(("killed", None, "killed without warning, then restarted by Kubernetes"), size=18, left=36)
    return d


SHADOW = (
    "Shadow testing. Requests recorded from production are replayed against the running version and the new version, each with its own copy of the database. All responses and tables are "
    "compared. If they are equal the release continues, and any difference blocks it. All 22 planted bugs were found, and recording adds 7.5 microseconds per request."
)


def shadow(theme):
    d = Big(W, 560, theme, SHADOW)
    d.area(186, 24, 362, 400, "Isolated copy", "sync")
    tape = d.part(92, 240, None, "Recorded", "requests", glyph="Receipt")
    compare = d.part(654, 240, None, "Compare", glyph="Scale", rim="watch")
    for y, name, ink, rim in ((134, "Running version", "sync", "tile_rim"), (310, "New version", "good", "good")):
        app = d.part(300, y, "ruby", name, rim=rim)
        db = d.part(470, y, "cockroach", "Database")
        d.go((tape.R[0], 240 + (-14 if y < 240 else 14)), (212, 240 + (-14 if y < 240 else 14)), (212, y), app.L, ink=ink, flow=1)
        d.go(app.R, db.L, ink=ink, flow=1)
        d.go(db.R, (570, y), (570, 240 + (-14 if y < 240 else 14)), (compare.L[0], 240 + (-14 if y < 240 else 14)), ink="watch", flow=1)
    d.pill(654, 352, "Equal: release", "good")
    d.pill(654, 400, "Different: block", "bad")
    d.figure(222, 498, "22 of 22", "planted bugs found", "good")
    d.figure(578, 498, "7.5 µs", "added per request")
    d.key(("sync", None, "running version"), ("good", None, "new version"), ("watch", None, "results to compare"), size=18, left=36)
    return d


POLICY = (
    "Authorization. Every request asks three things: who, which action, and on what. Cedar policies inside the service allow or deny it, and anything not explicitly allowed is denied. "
    "The example policy forbids people at the till from acting for an inactive shop. 13 policies cover 195 actions, and a decision takes less than 1 microsecond."
)


def policy(theme):
    d = Big(W, 510, theme, POLICY)
    for y, glyph, word in ((112, "UserRound", "Who"), (196, "CreditCard", "Action"), (280, "Store", "Shop")):
        d.box(24, y - 32, 150, 64, r=14, fill="panel", rim="edge")
        d.icon(glyph, 42, y - 14, 28, "app")
        d.text(84, y + 7, word, 21, 600)
    d.area(234, 24, 358, 376, None, "good", strong=True)
    d.tile("cedar", 282, 72, 56)
    d.text(324, 80, "One of 13 policies", 21, HEAD)
    for i, (indent, row) in enumerate(((0, "forbid ("), (1, "principal in"), (2, 'Role::"AT_THE_TILL",'), (1, "action,"), (1, "resource is Merchant"), (0, ")"), (0, "when { !resource.active };"))):
        d.text(258 + indent * 22, 140 + i * 32, row, 20, 500, "good")
    d.text(258, 374, "An inactive shop cannot use its till", 18, 400, "soft")
    d.go((178, 196), (228, 196), flow=1)
    d.go((596, 160), (640, 160), ink="good", flow=1)
    d.go((596, 232), (640, 232), ink="bad", flow=1)
    d.pill(704, 160, "Allow", "good", 21)
    d.pill(704, 232, "Deny", "bad", 21)
    d.text(704, 276, "by default", 18, 400, "soft", "middle")
    d.figure(150, 454, "13", "policies")
    d.figure(400, 454, "195", "actions")
    d.figure(650, 454, "< 1 µs", "per decision")
    d.key(("sync", None, "request"), ("good", None, "allowed"), ("bad", None, "denied"), size=18, left=36)
    return d


SPEED = "99th percentile latency and its target, in milliseconds. " + ", ".join(f"{label}: {numbers()[name][3]} of {numbers()[name][1]}" for name, label in SHOWN) + "."


def speed(theme):
    rows = sorted(SHOWN, key=lambda row: numbers()[row[0]][3])
    d = Big(W, 130 + 62 * len(rows), theme, SPEED)
    d.text(36, 62, "99th percentile, in milliseconds", 23, HEAD)
    d.box(612, 44, 22, 22, r=6, fill="app", rim=None)
    d.text(642, 62, "result", 18, 400, "soft")
    d.box(704, 44, 22, 22, r=6, fill="bar", rim=None)
    d.text(734, 62, "limit", 18, 400, "soft")
    longest = max(numbers()[name][1] for name, _ in rows)
    for i, (name, label) in enumerate(rows):
        target, got, y = numbers()[name][1], numbers()[name][3], 96 + i * 62
        k = 336 / longest
        d.text(36, y + 28, label, 19, 500)
        d.box(330, y, target * k, 40, r=8, fill="bar", rim=None)
        d.box(330, y, got * k, 40, r=8, fill="app", rim=None)
        w = d.text(330 + target * k + 14, y + 29, str(got), 23, HEAD, tabular=True)
        d.text(330 + target * k + 20 + w, y + 28, f"of {target}", 17, 400, "soft", tabular=True)
    return d


DRAWN = {"system": system, "stack": stack, "books": books, "proving": proving, "together": together, "everything": everything, "shadow": shadow, "policy": policy, "speed": speed}
ALT = {"system": SYSTEM, "stack": STACK, "books": BOOKS, "proving": PROVING, "together": TOGETHER, "everything": EVERYTHING, "shadow": SHADOW, "policy": POLICY, "speed": SPEED}


def many(theme):
    return {f"readme/{name}": draw(theme) for name, draw in DRAWN.items()}
