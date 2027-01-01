"""Three cells, each a jwallet of its own, and a shop that leaves the busy one."""

from tech import Diagram

ALT = (
    "jwallet as three cells. The router runs inside edge_api: it reads the cell from the ID, allows at most 16 waiting calls per cell, and stops calling a cell that does not respond. Each "
    "cell has its own core, mover and CockroachDB, and shares nothing. Cell A is overloaded, so its mover offers a shop to cell B, copies it there and switches it over while it keeps "
    "selling. Money from a wallet in one cell to a shop in another moves in three steps. No shared component can take all three cells down."
)
X = (60, 480, 900)


def draw(theme):
    d = Diagram(1290, 760, theme, ALT)
    edge = d.node(720, 80, "rails", "edge_api, with the router inside", ["the ID names the cell;", "at most 16 waiting calls per cell"], side=True)
    for x, name, state in zip(X, "ABC", ("overloaded", "spare capacity", "spare capacity")):
        d.group(x, 190, 330, 370, f"Cell {name}: {state}", "app", "cockroach")
        core = d.node(x + 240, 290, "ruby", "core")
        mover = d.node(x + 90, 290, "ruby", "mover")
        base = d.node(x + 240, 450, "cockroach", "CockroachDB", "shops and wallets")
        d.wire(core.B, base.T, ink="sync")
        d.wire((x + 90, mover.B[1]), (x + 90, 450), base.L, ink="event")
        d.wire((720, edge.B[1]), (720, 165), (x + 240, 165), core.T, ink="sync")
    d.wire((390, 540), (480, 540), ink="event", label="a shop", at=(435, 526))
    d.panel(60, 600, 370, 130, "Cell failure", ["After five timeouts the router stops", "waiting for the cell. One probe a", "second detects recovery."])
    d.panel(480, 600, 370, 130, "Cell overload", ["Above 70% for 20 s, the cell picks", "shops with the most load per byte", "to copy and offers them to others."])
    d.panel(900, 600, 330, 130, "Shared components", ["None. No central router, no", "central balancer, no lookup", "table of shop locations."])
    d.key(("sync", None, "request"), ("event", None, "copying a shop"))
    return d
