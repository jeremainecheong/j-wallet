"""Everything jwallet does, on one page."""

from tech import Diagram

ALT = "The features of jwallet in eight groups: paying, loyalty, point of sale, online, billing, money, customer app, and developers and operations. docs/features.md lists them all with links."
GROUPS = [
    ("Paying", [("QrCode", "Scan to pay"), ("Wallet", "Wallet balance"), ("CreditCard", "Cards, guest checkout"), ("Users", "Split bills, requests"), ("Landmark", "Bank top-ups"), ("Repeat", "Planned payments"), ("ShieldCheck", "Payment receipts")]),
    ("Loyalty", [("Award", "Stamp cards"), ("Repeat", "Cash back"), ("Wallet", "Prepaid deals"), ("Gift", "Gift cards"), ("Tag", "Discount codes"), ("Mail", "Campaigns"), ("Users", "Customer list")]),
    ("Point of sale", [("Store", "Till"), ("Lock", "Staff PINs, roles"), ("Clock", "Hours and tips"), ("MapPin", "Several locations"), ("Receipt", "Tax and receipts"), ("BookOpen", "End of day"), ("Monitor", "Several tills")]),
    ("Online", [("Browser", "Online store"), ("Clock", "Order ahead"), ("Layers", "Items and stock"), ("QrCode", "Payment links"), ("Monitor", "Buy buttons"), ("Webhook", "WooCommerce"), ("Receipt", "Pickup times")]),
    ("Billing", [("Invoice", "Invoices, quotes"), ("Repeat", "Subscriptions"), ("Award", "Passes"), ("Bell", "Reminders"), ("Layers", "Plans for shops"), ("Receipt", "Refunds"), ("Scale", "Tax by item")]),
    ("Money", [("Landmark", "Daily payouts"), ("Clock", "Instant payouts"), ("TrendingUp", "Sales reports"), ("BookOpen", "Xero, QuickBooks"), ("Scale", "Disputes"), ("ShieldCheck", "Fraud checks"), ("Users", "Teams and roles")]),
    ("Customer app", [("Phone", "Phone app"), ("Wallet", "Savings pots"), ("TrendingUp", "Budgets"), ("Key", "Passkeys"), ("Bell", "Notifications"), ("UserRound", "Data export, deletion"), ("Receipt", "Statements")]),
    ("Developers, operations", [("Webhook", "REST API, webhooks"), ("Layers", "3 client libraries"), ("Search", "Console, search"), ("Switches", "Feature switches"), ("Activity", "Status page"), ("ShieldCheck", "Audit log"), ("Store", "Live demo")]),
]  # fmt: skip


def draw(theme):
    d = Diagram(1290, 816, theme, ALT)
    for i, (title, rows) in enumerate(GROUPS):
        x, y = 26 + (i % 4) * 312, 30 + (i // 4) * 383
        d.box(x, y, 302, 369, r=8, fill="panel", rim="edge", width=1.2)
        d.box(x, y, 302, 46, r=8, fill="app", rim=None)
        d.text(x + 18, y + 30, title, 18.5, 700, "paper")
        for j, (glyph, name) in enumerate(rows):
            yy = y + 78 + j * 43
            d.icon(glyph, x + 18, yy - 13, 26, "app")
            d.text(x + 58, yy + 6, name, 17, 500)
    return d
