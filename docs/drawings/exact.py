"""Exact reports from ClickHouse: one moment divides what each database answers for."""

from tech import Diagram

ALT = (
    "How a ClickHouse report stays exact although ClickHouse is seconds behind. Core commits sales to CockroachDB. A changefeed sends the ID of every journal to Kafka, with resolved "
    "timestamps that mark everything up to that time as sent. The reports feed reads those journals from the ledger, writes them to ClickHouse and records the timestamp. A report reads "
    "everything up to that timestamp from ClickHouse and the remaining seconds from the ledger, so every sale is counted exactly once. An audit compares each shop's rows with its ledger "
    "balances. If ClickHouse is unavailable, reports use the stored days in CockroachDB."
)


def draw(theme):
    d = Diagram(1290, 560, theme, ALT)
    core = d.node(90, 130, "ruby", "core", ["commits a sale"], rim="app")
    ledger = d.node(330, 130, "cockroach", "CockroachDB", ["the ledger"], rim="data", size=76)
    kafka = d.node(590, 130, "kafka", "Kafka", ["ids of journals"])
    feed = d.node(850, 130, "ruby", "reports-feed", ["reads their", "entries, writes rows"], badge="kafka")
    click = d.node(1130, 130, "clickhouse", "ClickHouse", ["columnar", "copy"], rim="data", size=76)
    d.wire(core.R, ledger.L, ink="sync")
    d.wire(ledger.R, kafka.L, ink="event", label="changefeed")
    d.wire(kafka.R, feed.L, ink="event")
    d.wire(feed.R, click.L, ink="sync", label="rows")
    d.wire(feed.T, (850, 46), (330, 46), ledger.T, ink="sync", both=True, label="journal entries, and the timestamp reached", at=(590, 46))

    d.group(60, 270, 1170, 190, "One report, up to now", "good", glyph="Clock")
    d.group(90, 326, 800, 104, "", "data", width=1.6)
    d.text(116, 366, "ClickHouse", 18, 700, "ink")
    d.text(116, 394, "all commits up to the cut-off: years of data in milliseconds", 15.5, 400, "soft")
    d.group(902, 326, 298, 104, "", "app", width=1.6)
    d.text(926, 366, "Ledger", 18, 700, "ink")
    d.text(926, 394, "the last few seconds", 15.5, 400, "soft")
    d.text(896, 314, "cut-off", 15.5, 700, "good", "middle")
    d.text(645, 500, "Every sale is counted exactly once. An audit compares each shop's rows with its ledger balances.", 15.5, 500, "ink", "middle")
    d.text(645, 524, "If ClickHouse is down, behind or off by a cent, reports use the stored days in CockroachDB", 15.5, 500, "ink", "middle")
    d.key(("sync", None, "read or write"), ("event", None, "event"))
    return d
