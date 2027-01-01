"""Every part on at once, and killed one after another. Figures: docs/scorecard.md, "Everything at once"."""

from tech import Diagram

ALT = (
    "Fault injection with every component on one 4-core Kubernetes machine. While customers paid, every component was killed without warning, one every 25 seconds: core, edge_api, Redis, "
    "Kafka, ClickHouse, the schema registry, the data lake and its storage, Flink, Temporal and its database, Vault, the monitoring, a proxy, the mesh, KEDA, Argo, the workers and "
    "CockroachDB. In two runs all 7,810 requests each were answered, 97.6 and 96.1 percent of them on the first try, and none of 2,329 confirmed transactions was lost. Afterwards the ledger, "
    "the sealed log and the data lake agreed. Cells, regions, shadow testing, the ledger engine and the replicated setup were not included."
)
PARTS = [
    ("ruby", "core"), ("rails", "edge_api"), ("redis", "Redis"), ("kafka", "Kafka"), ("clickhouse", "ClickHouse"), ("apicurio", "Apicurio"), ("spark", "Spark"),
    ("seaweedfs", "SeaweedFS"), ("flink", "Flink"), ("temporal", "Temporal"), ("postgres", "Postgres"), ("vault", "Vault"), ("grafana", "monitoring"), ("istio", "proxy"),
    ("istio", "service mesh"), ("keda", "KEDA"), ("argo", "Argo"), ("ruby", "workers"), ("cockroach", "CockroachDB"),
]  # fmt: skip


def draw(theme):
    d = Diagram(1290, 850, theme, ALT)
    people = d.node(90, 250, None, "Customers", ["15 requests", "a second"], glyph="Users")
    d.group(190, 34, 1070, 470, "Single-machine Kubernetes cluster: one component killed every 25 seconds", "cluster", "kubernetes")
    d.wire(people.R, (190, 250), ink="sync")
    for i, (logo, name) in enumerate(PARTS):
        row, place = divmod(i, 7)
        x, y = 268 + place * 152, 128 + row * 134
        d.node(x, y, logo, name, size=58, title_size=16)
        d.box(x + 16, y - 42, 26, 26, r=13, fill="bad", rim=None)
        d.icon("X", x + 21, y - 37, 16, "paper")
    d.text(950, 388, "Database logins were also", 15.5, 400, "soft")
    d.text(950, 410, "revoked and a changefeed", 15.5, 400, "soft")
    d.text(950, 432, "cancelled. All recovered", 15.5, 400, "soft")

    for x, value, words, ink in (
        (40, "7,810 of 7,810", "requests answered in each of two runs", "ink"),
        (460, "97.6% and 96.1%", "succeeded on the first try", "ink"),
        (868, "0 of 2,329", "confirmed transactions lost", "good"),
    ):
        d.text(x, 562, value, 27, 700, ink, tabular=True)
        d.text(x, 588, words, 16, 400, "soft")
    d.panel(
        30,
        622,
        392,
        196,
        "Verified afterwards",
        ["All journals sum to zero, all balances", "match their entries, and all journals are", "in the signed log. The data lake matches", "the database in all 260,299 rows"],
        15.5,
    )
    d.panel(
        449,
        622,
        392,
        196,
        "Capacity",
        ["About 20 everyday requests a second with", "everything enabled. At 30, page requests", "are rejected but payments are not. A setup", "without the extras serves 150"],
        15.5,
    )
    d.panel(
        868,
        622,
        392,
        196,
        "Not included",
        ["Cells, regions, shadow testing, the ledger", "engine and the multi-replica setup were", "tested separately. Nothing ran on several", "machines"],
        15.5,
    )
    d.key(("sync", None, "requests"), ("killed", None, "killed without warning"))
    return d
