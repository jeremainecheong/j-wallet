"""Who may do what, in one place, and features that can be switched off."""

from tech import Diagram

ALT = (
    "Authorization and feature flags. Thirteen Cedar policies decide 195 actions, inside the calling service, in under a microsecond; anything not allowed by a policy is denied. Every "
    "replica of core keeps the feature flags in memory and reads changes twice a second, so a change applies within half a second; a feature that keeps failing is turned off automatically. A "
    "flag stops new operations and lets existing ones finish."
)


def draw(theme):
    d = Diagram(1290, 750, theme, ALT)
    d.group(30, 34, 1230, 320, "Permissions", "good", "cedar")
    for x, y, logo, name in ((100, 130, "rails", "edge_api"), (220, 130, "ruby", "core"), (100, 250, "nextjs", "console"), (220, 250, "ruby", "mailer")):
        d.node(x, y, logo, name, size=54)
    d.box(380, 88, 440, 236, r=6, fill="panel", rim="good", width=1.5)
    d.text(398, 118, "One of 13 rules", 16.5, 600)
    for i, (indent, row) in enumerate(((0, "forbid ("), (1, 'principal in Role::"AT_THE_TILL",'), (1, "action,"), (1, "resource is Merchant"), (0, ")"), (0, "when { !resource.active };"))):
        d.text(398 + indent * 22, 150 + i * 23, row, 15.5, 500, "good")
    d.text(398, 304, "An inactive shop cannot use its till", 15, 400, "soft")
    d.wire((270, 200), (374, 200), ink="sync")
    d.text(900, 118, "Evaluated in process", 16.5, 600)
    d.text(900, 140, "under 1 microsecond, no network call", 15, 400, "soft")
    d.text(900, 182, "Denied by default", 16.5, 600)
    for i, row in enumerate(("no matching rule, conflicting rules or an", "unknown role means no. An unknown action", "is always an error")):
        d.text(900, 204 + i * 21, row, 15, 400, "soft")
    d.text(900, 282, "Full coverage", 16.5, 600)
    d.text(900, 304, "tests call every endpoint with every role", 15, 400, "soft")
    d.wire((826, 200), (884, 200), ink="good")

    d.group(30, 384, 1230, 336, "Feature flags", "watch", glyph="Switches")
    staff = d.node(100, 500, None, "Staff", ["or automatic", "shut-off"], glyph="UserRound")
    base = d.node(330, 500, "cockroach", "flag", "one row")
    d.wire(staff.R, base.L, ink="watch", label="turn off", at=(215, 500))
    for i, y in enumerate((452, 560)):
        d.node(560, y, "ruby", f"core {i + 1}", ["all flags", "in memory"], side=True, size=54)
        d.wire((base.R[0], 500), (450, 500), (450, y), (529, y), ink="watch", dash="6 4")
    d.text(366, 590, "twice a", 15, 500, "watch")
    d.text(366, 610, "second", 15, 500, "watch")
    for i, (question, answer) in enumerate((("Turned off?", "Off for everyone"), ("Set for this shop?", "That setting applies"), ("Otherwise", "percentage rollout, by shop"))):
        y = 430 + i * 62
        d.number(776, y + 16, i + 1)
        d.text(800, y + 14, question, 16.5, 600)
        d.text(800, y + 35, answer, 15, 400, "soft")
    d.text(50, 660, "0.19 s", 23, 700, "ink", tabular=True)
    d.text(50, 684, "to turn off on every replica", 15, 400, "soft")
    d.text(450, 660, "200 of 200 paid", 23, 700, "good", tabular=True)
    d.text(450, 684, "with group commit broken, 16 after a retry", 15, 400, "soft")
    d.text(880, 660, "Existing purchases still work", 17, 600)
    d.text(880, 684, "only new purchases are blocked", 15, 400, "soft")
    d.key(("sync", None, "request"), ("good", None, "decision"), ("watch", None, "change"), ("watch", "6 4", "read into memory"))
    return d
