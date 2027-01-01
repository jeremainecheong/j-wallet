"""A new version gets a few customers first, and goes away by itself when it is worse."""

from tech import Diagram

ALT = (
    "A canary release on Kubernetes. Requests from the website and from shops go through Istio's waypoint proxy, which sends 95% to the old version and 5% to the new one. Prometheus collects "
    "the same metrics for both: errors, rejections, slow calls, crashes and ledger balance checks. Argo Rollouts compares them every 15 seconds. Eight passes in a row move the new version to "
    "25%, then 50%, then 100%. Two failures in a row return all traffic to the old version, which kept running, within seconds. With too little traffic for 30 minutes, the rollout pauses "
    "until an operator decides."
)
STEPS = ((5, "5%"), (25, "25%"), (50, "50%"), (100, "100%"))


def draw(theme):
    d = Diagram(1290, 640, theme, ALT)
    people = d.node(90, 150, None, "Requests", ["the website,", "shops, tills"], glyph="Users")
    d.group(200, 36, 1050, 330, "Kubernetes, inside the Istio mesh", "cluster", "kubernetes")
    proxy = d.node(330, 150, "istio", "waypoint proxy", ["balances calls,", "not connections"])
    old = d.node(620, 110, "ruby", "old version", "keeps all replicas", side=True)
    new = d.node(620, 220, "ruby", "new version", "one replica", side=True, rim="good")
    prom = d.node(960, 160, "prometheus", "Prometheus", ["metrics of both", "versions, live"], side=True)
    argo = d.node(960, 300, "argo", "Argo Rollouts", ["checks every 15 s,", "shifts traffic"], side=True)
    d.wire(people.R, proxy.L, ink="sync")
    d.wire((361, 140), (470, 140), (470, 110), old.L, ink="sync", label="95%", at=(530, 110))
    d.wire((361, 160), (470, 160), (470, 220), new.L, ink="good", label="5%", at=(530, 220))
    d.wire((806, 110), (860, 110), (860, 150), (929, 150), ink="event")
    d.wire((806, 220), (860, 220), (860, 170), (929, 170), ink="event")
    d.wire(argo.T, prom.B, ink="line")
    d.wire(argo.L, (330, 300), (330, 250), ink="line", dash="6 4", label="weights", at=(560, 300))

    d.text(40, 416, "Rollout steps", 17, 600)
    for i, (share, name) in enumerate(STEPS):
        x = 40 + i * 180
        d.box(x, 434, 150, 26, r=4, fill="panel", rim="edge", width=1.2)
        d.box(x, 434, 150 * share / 100, 26, r=4, fill="good", rim=None)
        d.text(x, 484, name, 16, 600)
        if i < 3:
            d.text(x, 505, "2.5 minutes or more", 14.5, 400, "soft")
            d.wire((x + 152, 447), (x + 178, 447), ink="line")
    d.panel(790, 412, 460, 104, "Metrics compared, per operation and overall", ["Error, rejection and slow-request rates;", "crashes; and ledger balance checks"])
    for i, (ink, title, words) in enumerate(
        (
            ("good", "Passes 8 times in a row", "next traffic step"),
            ("bad", "Fails twice in a row", "all traffic returns to the old version within seconds"),
            ("line", "Too little traffic for 30 minutes", "paused until an operator decides"),
        )
    ):
        x = (40, 390, 850)[i]
        d.box(x, 556, 10, 44, r=3, fill=ink, rim=None)
        d.text(x + 22, 574, title, 16, 600)
        d.text(x + 22, 596, words, 15, 400, "soft")
    d.key(
        ("sync", None, "requests to the old version"),
        ("good", None, "requests to the new version"),
        ("event", None, "metrics"),
        ("line", None, "queries"),
        ("line", "6 4", "changes the traffic split"),
    )
    return d
