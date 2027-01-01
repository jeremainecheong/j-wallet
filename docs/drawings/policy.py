"""Who may do what, in one place, and features that can be switched off."""

from tech import Diagram

ALT = (
    "Two questions before anything happens. May this person do this? Thirteen rules in Cedar decide 195 actions, inside the service that asks, in under a microsecond; what no rule allows is "
    "refused. Is this feature on for this shop? Every copy of core keeps the switches in memory and reads changes twice a second, so a stop arrives within half a second; a feature that keeps "
    "failing switches itself off. A switch stops what begins, never what was promised."
)


def draw(theme):
    d = Diagram(1290, 750, theme, ALT)
    d.group(30, 34, 1230, 320, "May this person do this?", "good", "cedar")
    for x, y, logo, name in ((100, 130, "rails", "edge_api"), (220, 130, "ruby", "core"), (100, 250, "nextjs", "console"), (220, 250, "ruby", "mailer")):
        d.node(x, y, logo, name, size=54)
    d.box(380, 88, 440, 236, r=6, fill="panel", rim="good", width=1.5)
    d.text(398, 118, "One of 13 rules", 16.5, 600)
    for i, (indent, row) in enumerate(((0, "forbid ("), (1, 'principal in Role::"AT_THE_TILL",'), (1, "action,"), (1, "resource is Merchant"), (0, ")"), (0, "when { !resource.active };"))):
        d.text(398 + indent * 22, 150 + i * 23, row, 15.5, 500, "good")
    d.text(398, 304, "A stopped shop closes its till", 15, 400, "soft")
    d.wire((270, 200), (374, 200), ink="sync")
    d.text(900, 118, "Asked in the process itself", 16.5, 600)
    d.text(900, 140, "under 1 microsecond, no network", 15, 400, "soft")
    d.text(900, 182, "When in doubt, no", 16.5, 600)
    for i, row in enumerate(("no rule, two that disagree, an unknown", "role: refused. An unknown action is an", "error for everybody")):
        d.text(900, 204 + i * 21, row, 15, 400, "soft")
    d.text(900, 282, "Nothing can forget to ask", 16.5, 600)
    d.text(900, 304, "a test tries every endpoint with every role", 15, 400, "soft")
    d.wire((826, 200), (884, 200), ink="good")

    d.group(30, 384, 1230, 336, "Is this feature on, for this shop?", "watch", glyph="Switches")
    staff = d.node(100, 500, None, "Staff", ["or the", "feature itself"], glyph="UserRound")
    base = d.node(330, 500, "cockroach", "one row", "that changes")
    d.wire(staff.R, base.L, ink="watch", label="stop", at=(215, 500))
    for i, y in enumerate((452, 560)):
        d.node(560, y, "ruby", f"core {i + 1}", ["all switches", "in memory"], side=True, size=54)
        d.wire((base.R[0], 500), (450, 500), (450, y), (529, y), ink="watch", dash="6 4")
    d.text(366, 590, "twice a", 15, 500, "watch")
    d.text(366, 610, "second", 15, 500, "watch")
    for i, (question, answer) in enumerate((("Stopped?", "Then nobody has it"), ("Decided for this shop?", "Then that counts"), ("Otherwise", "its number, 0 to 99, against the share"))):
        y = 430 + i * 62
        d.number(776, y + 16, i + 1)
        d.text(800, y + 14, question, 16.5, 600)
        d.text(800, y + 35, answer, 15, 400, "soft")
    d.text(50, 660, "0.19 s", 23, 700, "ink", tabular=True)
    d.text(50, 684, "until a stop has reached the other copies", 15, 400, "soft")
    d.text(450, 660, "200 of 200 paid", 23, 700, "good", tabular=True)
    d.text(450, 684, "with the fast way of paying broken: 16 asked twice", 15, 400, "soft")
    d.text(880, 660, "What was promised stays", 17, 600)
    d.text(880, 684, "nobody buys a new deal, everybody spends theirs", 15, 400, "soft")
    return d
