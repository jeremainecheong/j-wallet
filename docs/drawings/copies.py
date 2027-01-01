"""Several copies of everything that takes a payment, on Kubernetes."""

from tech import Diagram

ALT = (
    "Several replicas on Kubernetes. A load balancer spreads visitors over two to four replicas of web, edge_api and core, scaled when their CPU use passes 600 millicores. edge_api finds "
    "every replica of core through a headless service and calls them round robin. Core connects to three CockroachDB servers, each on its own machine. Every row is on all three and a commit "
    "needs two, so losing one server loses no data."
)


def draw(theme):
    d = Diagram(1290, 760, theme, ALT)
    d.group(170, 34, 1086, 640, "Kubernetes, with the copies component", "cluster", "kubernetes")
    user = d.node(80, 330, None, "Visitors", glyph="Users")
    front = d.node(250, 330, "haproxy", "Balancer", ["HAProxy or", "a Service"])
    names = {}
    for x, logo, title in ((430, "nextjs", "web"), (640, "rails", "edge_api"), (850, "ruby", "core")):
        d.group(x - 74, 92, 148, 478, title, "app", glyph="Repeat", dash="7 5")
        for i, y in enumerate((186, 316, 446)):
            names[title, i] = d.node(x, y, logo, "" if i == 2 else f"copy {i + 1}", size=62, rim="tile_rim")
        d.text(x, 503, "up to 4 copies", 15.5, 600, "ink", "middle")
        d.text(x, 524, "scales above", 15, 400, "soft", "middle")
        d.text(x, 543, "600m CPU", 15, 400, "soft", "middle")
    d.group(990, 92, 246, 478, "CockroachDB: 3 servers", "data", glyph="Layers", dash="7 5")
    db = [d.node(1070, y, "cockroach", f"server {i + 1}", "own machine", side=True, rim="data", title_size=17, sub_size=14.5) for i, y in enumerate((186, 316, 446))]
    d.text(1113, 510, "3 copies of every row,", 15, 400, "soft", "middle")
    d.text(1113, 530, "2 needed to commit", 15, 400, "soft", "middle")

    d.wire(user.R, front.L, ink="sync")
    d.wire(front.R, (320, 330), (320, 186), names["web", 0].L, ink="sync")
    d.wire(front.R, (320, 330), (320, 316), names["web", 1].L, ink="sync")
    for a, b, gap, words in (("web", "edge_api", 535, None), ("edge_api", "core", 745, "round robin")):
        for i in (0, 1):
            d.wire(names[a, i].R, names[b, i].L, ink="sync")
            d.wire(names[a, i].R, (gap, (186, 316)[i]), (gap, (316, 186)[i]), names[b, 1 - i].L, ink="sync", width=1.2)
    for i in (0, 1):
        d.wire(names["core", i].R, db[i].L, ink="sync")
    d.wire(names["core", 1].R, (955, 316), (955, 446), db[2].L, ink="sync", width=1.2)
    d.wire(db[0].B, db[1].T, ink="data", both=True)
    d.wire(db[1].B, db[2].T, ink="data", both=True)
    for i, (glyph, title, sub) in enumerate(
        [
            ("Repeat", "Autoscalers", "2 to 4 copies"),
            ("ShieldCheck", "Disruption budgets", "one pod at a time"),
            ("Activity", "Headless DNS", "gRPC round robin"),
            ("MapPin", "Topology spread", "one database node per host"),
        ]
    ):
        d.node(212 + i * 262, 624, None, title, sub, glyph=glyph, side=True, size=50, title_size=16.5, sub_size=14.5)
    d.legend(190, 716, ("sync", None, "request"), ("data", None, "replication (Raft)"))
    d.text(700, 721, "Single instance: Kafka, Redis, Temporal", 15, 400, "soft")
    return d
