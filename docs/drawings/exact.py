"""Exact reports from ClickHouse: one moment divides what each database answers for."""

from tech import Diagram

ALT = (
    "How a report from ClickHouse is exact although ClickHouse is seconds behind. Core commits sales to CockroachDB. A changefeed sends the id of every journal to Kafka, "
    "and from time to time says that everything up to a moment has been sent. The reports feed reads what those journals did from the ledger, writes it to ClickHouse, and "
    "then notes the moment. A report takes everything committed up to that moment from ClickHouse, and the seconds after it from the ledger, so no sale is missing and "
    "none counts twice. An audit compares each shop's rows with the ledger's balances, and the stored days in CockroachDB answer when ClickHouse cannot."
)


def draw(theme):
    d = Diagram(1290, 560, theme, ALT)
    core = d.node(90, 130, "ruby", "core", ["commits a sale"], rim="app")
    ledger = d.node(330, 130, "cockroach", "CockroachDB", ["the ledger"], rim="data", size=76)
    kafka = d.node(590, 130, "kafka", "Kafka", ["ids of journals"])
    feed = d.node(850, 130, "ruby", "reports-feed", ["reads what they", "did, writes rows"], badge="kafka")
    click = d.node(1130, 130, "clickhouse", "ClickHouse", ["a copy, column", "by column"], rim="data", size=76)
    d.wire(core.R, ledger.L, ink="sync")
    d.wire(ledger.R, kafka.L, ink="event", label="changefeed")
    d.wire(kafka.R, feed.L, ink="event")
    d.wire(feed.R, click.L, ink="sync", label="rows")
    d.wire(feed.T, (850, 46), (330, 46), ledger.T, ink="sync", both=True, label="what each journal did, and the moment reached", at=(590, 46))

    d.group(60, 270, 1170, 190, "One report, as of now", "good", glyph="Clock")
    d.group(90, 326, 800, 104, "", "data", width=1.6)
    d.text(116, 366, "ClickHouse", 18, 700, "ink")
    d.text(116, 394, "everything committed up to the moment: years, in milliseconds", 15.5, 400, "soft")
    d.group(902, 326, 298, 104, "", "app", width=1.6)
    d.text(926, 366, "The ledger itself", 18, 700, "ink")
    d.text(926, 394, "the seconds after it", 15.5, 400, "soft")
    d.text(896, 314, "the moment", 15.5, 700, "good", "middle")
    d.text(645, 500, "Every sale is on exactly one side. An audit holds each shop's rows against the ledger's balances;", 15.5, 500, "ink", "middle")
    d.text(645, 524, "when ClickHouse is away, late or off by a cent, the stored days in CockroachDB answer instead", 15.5, 500, "ink", "middle")
    return d
