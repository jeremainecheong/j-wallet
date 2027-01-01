"""The data lake: how a change gets there exactly once, and why nobody reads half a load."""

from tech import Diagram

ALT = (
    "How the data lake is loaded. CockroachDB changefeeds write every change to files in SeaweedFS, with resolved timestamps that mark the data as complete up to that time. Spark loads the "
    "new rows up to that timestamp into Iceberg tables, without names or other personal text. Each load brings every table up to the same timestamp, checks that the new ledger entries "
    "balance, and then publishes the version of each table in one database row. Readers use that row, so a load is visible in full or not at all. Once a day every row is compared with the "
    "database, and files holding deleted customers' data are removed."
)


def draw(theme):
    d = Diagram(1290, 576, theme, ALT)
    db = d.node(110, 140, "cockroach", "CockroachDB", ["ledger, events,", "orders, payments"], rim="data", size=76)
    files = d.node(400, 140, "seaweedfs", "SeaweedFS", ["raw files,", "deleted after load"])
    spark = d.node(670, 140, "spark", "Spark", ["new rows, once,", "no personal data"], rim="app", size=76)
    lake = d.node(940, 140, "iceberg", "Iceberg tables", ["9 tables, stored", "in SeaweedFS"], rim="data", size=76)
    asks = d.node(1190, 140, None, "Queries", ["any past day,", "retention"], glyph="Search")
    d.wire(db.R, files.L, ink="event", label="changefeeds")
    d.wire(files.R, spark.L, ink="sync")
    d.wire(spark.R, lake.L, ink="sync")
    d.wire(lake.R, asks.L, ink="watch", dash="6 4")
    d.wire(db.T, (110, 40), (670, 40), spark.T, ink="outside", dash="6 4", label="deleted customers, removed here too", at=(400, 40))

    d.group(60, 268, 1170, 218, "Each load is idempotent: safe to kill and rerun at any point", "good", glyph="Repeat")
    rows = [("postings", 760), ("payments", 612), ("orders", 884)]
    moment = 700
    for i, (name, end) in enumerate(rows):
        y = 330 + i * 38
        d.text(96, y + 17, name, 15.5, 600, "ink")
        d.box(190, y, moment - 190, 24, r=5, fill="data", rim="paper")
        d.box(moment + 2, y, max(end - moment, 24), 24, r=5, fill="bar", rim="paper")
    d.rule(moment, 318, moment, 446, "good", 2.4)
    d.text(moment, 468, "resolved timestamp shared by all tables", 15, 600, "good", "middle")
    d.text(918, 354, "1  load every table up to it", 15.5, 500, "ink")
    d.text(918, 384, "2  check that the new entries balance", 15.5, 500, "ink")
    d.text(918, 414, "3  one row records the version", 15.5, 500, "ink")
    d.text(937, 434, "of each table: published", 15.5, 500, "ink")
    d.text(645, 526, "Readers use that row, so a load is visible in full or not at all. Once a day every row is compared with the database at that time,", 15.5, 500, "ink", "middle")
    d.text(645, 550, "and files holding deleted customers' data are removed. The app does not depend on the lake", 15.5, 500, "ink", "middle")
    d.key(("event", None, "changes"), ("sync", None, "load"), ("watch", "6 4", "read only"), ("outside", "6 4", "deletions"))
    return d
