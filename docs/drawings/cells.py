"""Three cells, each a jwallet of its own, and a shop that leaves the busy one."""

from tech import Diagram

ALT = (
    "jwallet as three cells. The caller, edge_api, holds the router itself: it reads from an id in which cell it was made, lets at most 16 calls wait for "
    "one cell, and stops asking a cell that does not answer. Each cell has its own core, its own mover and its own CockroachDB, and shares nothing. Cell A is "
    "too busy, so its mover asks cell B for room, copies a shop there and switches it over while it sells. Money from a wallet in one cell to a shop "
    "in another crosses in three steps. Nothing stands in the middle that could take all three down."
)
X = (60, 480, 900)


def draw(theme):
    d = Diagram(1290, 760, theme, ALT)
    edge = d.node(720, 80, "rails", "edge_api, with the router inside", ["the id says which cell;", "at most 16 calls wait for one cell"], side=True)
    for x, name, state in zip(X, "ABC", ("too busy", "has room", "has room")):
        d.group(x, 190, 330, 370, f"Cell {name}: {state}", "app", "cockroach")
        core = d.node(x + 240, 290, "ruby", "core")
        mover = d.node(x + 90, 290, "ruby", "mover")
        base = d.node(x + 240, 450, "cockroach", "CockroachDB", "shops and wallets")
        d.wire(core.B, base.T, ink="sync")
        d.wire((x + 90, mover.B[1]), (x + 90, 450), base.L, ink="event")
        d.wire((720, edge.B[1]), (720, 165), (x + 240, 165), core.T, ink="sync")
    d.wire((390, 540), (480, 540), ink="event", label="a shop", at=(435, 526))
    d.panel(60, 600, 370, 130, "A cell breaks", ["Five silent calls, and nobody waits for", "it any more. One call a second finds", "out whether it is back."])
    d.panel(480, 600, 370, 130, "A cell is too busy", ["Above 70% for 20 s its mover picks the", "shops that help most for the least", "copying, and asks others for room."])
    d.panel(900, 600, 330, 130, "Shared by all cells", ["Nothing. No central router, no", "central balancer, no table of", "who lives where."])
    return d
