"""The app's own icons and engraved drawings, as files that pages here can show."""

from kit import Drawing

SMALL = [
    "Activity",
    "Bell",
    "BookOpen",
    "Browser",
    "CreditCard",
    "Flag",
    "FlaskConical",
    "Key",
    "Landmark",
    "Layers",
    "LayoutDashboard",
    "Lock",
    "Mail",
    "Monitor",
    "Phone",
    "Receipt",
    "Repeat",
    "Scale",
    "Search",
    "Settings",
    "ShieldCheck",
    "Store",
    "Switches",
    "TrendingUp",
    "Users",
    "Wallet",
    "Webhook",
]
LARGE = ["bank", "cards", "coin", "id", "lost", "mail", "receipt", "scale", "shield", "wallet"]


def many(theme):
    made = {}
    for name in SMALL:
        made[f"icons/{name.lower()}"] = d = Drawing(24, 24, theme, "", panel=False)
        d.icon(name, 0, 0)
    for name in LARGE:
        made[f"icons/art-{name}"] = d = Drawing(96, 96, theme, "", panel=False)
        d.art(name, 0, 0, 96)
    return made
