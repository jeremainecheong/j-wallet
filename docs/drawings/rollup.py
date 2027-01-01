"""Reports: finished days are stored, today is added up live, and both agree with the ledger."""

from tech import Diagram

ALT = (
    "How reports are precomputed. Every figure is a sum of ledger postings. Fifteen minutes after a day ends in the shop's time zone, a schedule computes it once and stores it by hour, item "
    "and account. A report combines the stored days with today, computed on request by the same SQL. An hourly check compares stored days with the ledger."
)


def draw(theme):
    d = Diagram(1290, 430, theme, ALT)
    ledger = d.node(90, 210, "cockroach", "ledger.postings", ["every entry,", "immutable"], rim="data", size=70)
    job = d.node(360, 110, "temporal", "Every 15 minutes", ["days that ended in", "the shop's time zone"])
    d.group(520, 40, 300, 190, "Completed days, precomputed", "data", "cockroach")
    for i, (name, what) in enumerate((("reports.hours", "sales by hour, till, method"), ("reports.items", "items sold, and tax"), ("reports.accounts", "change in each balance"))):
        d.text(540, 104 + i * 42, name, 15.5, 600)
        d.text(540, 123 + i * 42, what, 14.5, 400, "soft")
    d.group(520, 270, 300, 110, "Today, computed on request", "good", glyph="Clock")
    d.text(540, 326, "the same SQL over", 15.5, 400, "soft")
    d.text(540, 348, "today's postings only", 15.5, 400, "soft")
    core = d.node(940, 210, "ruby", "core", "combines both", rim="app")
    outs = [("nextjs", None, "Dashboard", 84), ("xero", None, "Xero, QuickBooks", 210), ("resend", None, "Daily, weekly email", 336)]
    d.wire(ledger.R, (220, 210), (220, 110), job.L, ink="sync")
    d.wire(job.R, (514, 110), ink="sync")
    d.wire(ledger.R, (220, 210), (220, 325), (514, 325), ink="sync")
    d.wire((826, 135), (866, 135), (866, 210), core.L, ink="sync")
    d.wire((826, 325), (866, 325), (866, 210), core.L, ink="sync")
    for logo, _, name, y in outs:
        node = d.node(1090, y, logo, name, side=True, size=54, title_size=16)
        d.wire(core.R, *([] if y == 210 else [(1016, 210), (1016, y)]), node.L, ink="outside")
    d.text(645, 412, "recon compares every stored day with the ledger each hour. Reports never block payments", 15.5, 500, "ink", "middle")
    d.key(("sync", None, "ledger data"), ("outside", None, "finished report"))
    return d
