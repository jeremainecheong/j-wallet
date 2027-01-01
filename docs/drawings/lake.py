"""The data lake: how a change gets there exactly once, and why nobody reads half a load."""

from tech import Diagram

ALT = (
    "How all of history gets into the data lake. CockroachDB writes every change into files in SeaweedFS by itself, and from time to time promises that everything up to a "
    "moment is there. Spark brings the files into Iceberg tables: only what is new up to that moment, without names or anything a person typed. The figure shows one load. "
    "Every table is filled up to the same moment, the new part of the books is added up, and only then one row in the database names a version of each table. Readers go by "
    "that row, so they see the whole load or none of it. Once a day every row is compared with the database, and files that still know somebody who left are deleted."
)


def draw(theme):
    d = Diagram(1290, 576, theme, ALT)
    db = d.node(110, 140, "cockroach", "CockroachDB", ["ledger, events,", "orders, payments"], rim="data", size=76)
    files = d.node(400, 140, "seaweedfs", "SeaweedFS", ["files as they", "come, then deleted"])
    spark = d.node(670, 140, "spark", "Spark", ["what is new, once,", "without names"], rim="app", size=76)
    lake = d.node(940, 140, "iceberg", "Iceberg tables", ["9 of them, as files", "in SeaweedFS"], rim="data", size=76)
    asks = d.node(1190, 140, None, "Questions", ["any past day,", "who came back"], glyph="Search")
    d.wire(db.R, files.L, ink="event", label="changefeeds")
    d.wire(files.R, spark.L, ink="sync")
    d.wire(spark.R, lake.L, ink="sync")
    d.wire(lake.R, asks.L, ink="watch", dash="6 4")
    d.wire(db.T, (110, 40), (670, 40), spark.T, ink="outside", dash="6 4", label="who left, so that they leave here too", at=(400, 40))

    d.group(60, 268, 1170, 218, "One load, killed at any point and run again, ends the same", "good", glyph="Repeat")
    rows = [("lines", 760), ("payments", 612), ("orders", 884)]
    moment = 700
    for i, (name, end) in enumerate(rows):
        y = 330 + i * 38
        d.text(96, y + 17, name, 15.5, 600, "ink")
        d.box(190, y, moment - 190, 24, r=5, fill="data", rim="paper")
        d.box(moment + 2, y, max(end - moment, 24), 24, r=5, fill="bar", rim="paper")
    d.rule(moment, 318, moment, 446, "good", 2.4)
    d.text(moment, 468, "the moment the database promised for all tables", 15, 600, "good", "middle")
    d.text(918, 354, "1  fill every table up to it", 15.5, 500, "ink")
    d.text(918, 384, "2  add up the new part of the books", 15.5, 500, "ink")
    d.text(918, 414, "3  one row names a version", 15.5, 500, "ink")
    d.text(937, 434, "of each table: now it counts", 15.5, 500, "ink")
    d.text(645, 526, "Readers go by that row: the whole load, or none of it. Once a day every row is compared with the database as it was then,", 15.5, 500, "ink", "middle")
    d.text(645, 550, "and files that still know somebody who left are deleted. Nothing in the app waits for any of this", 15.5, 500, "ink", "middle")
    return d
