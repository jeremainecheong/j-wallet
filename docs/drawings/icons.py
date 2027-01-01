"""The app's own icons, as files that pages here can show."""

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


def many(theme):
    made = {}
    for name in SMALL:
        made[f"icons/{name.lower()}"] = d = Drawing(24, 24, theme, "", panel=False)
        d.icon(name, 0, 0, ink="brand")
    return made
