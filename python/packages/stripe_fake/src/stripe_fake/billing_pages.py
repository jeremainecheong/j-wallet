"""The pages Stripe hosts, for the fake: Checkout, the customer portal and invoices.

Plain HTML with forms, no scripts, so they work in any browser and in tests. They stand in for
checkout.stripe.com, billing.stripe.com and invoice.stripe.com.
"""

import time
import urllib.parse
from html import escape

from .billing import ENDED
from .errors import StripeError, invalid

# The numbers Stripe documents for testing, and the token each one behaves like.
CARD_NUMBERS = {
    "4242424242424242": ("pm_card_visa", "Pays"),
    "5555555555554444": ("pm_card_mastercard", "Pays, Mastercard"),
    "4000002500003155": ("pm_card_threeDSecure2Required", "Asks the bank to confirm"),
    "4000000000000002": ("pm_card_chargeDeclined", "Declined"),
    "4000000000009995": ("pm_card_chargeDeclinedInsufficientFunds", "Not enough funds"),
    "4000000000000341": ("pm_card_chargeCustomerFail", "Saves, then fails on renewal"),
}
STATUS = {"open": "Due", "paid": "Paid", "void": "Void", "uncollectible": "Uncollectible", "draft": "Draft"}

STYLE = """
:root{color-scheme:light dark;--bg:#f4f4f5;--card:#fff;--ink:#0a0a0b;--soft:#6b6b73;--line:#e4e4e7;--bad:#b42318}
@media(prefers-color-scheme:dark){:root{--bg:#0a0a0b;--card:#151517;--ink:#f4f4f5;--soft:#a1a1aa;--line:#2a2a2e;
--bad:#ff8a7a}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);line-height:1.5;
font:16px/1.5 ui-sans-serif,system-ui,-apple-system,"Segoe UI",sans-serif}
main{max-width:30rem;margin:0 auto;padding:3rem 1.25rem}
.test{display:inline-block;border:1px solid var(--line);border-radius:99px;padding:.1rem .65rem;font-size:.8rem;
color:var(--soft)}
section{background:var(--card);border:1px solid var(--line);border-radius:1rem;padding:1.5rem;margin-top:1.25rem}
h1{font-size:1.15rem;font-weight:600;margin:1rem 0 0}h2{font-size:1rem;margin:0 0 .75rem}p{margin:.35rem 0}
.amount{font-size:2.4rem;font-weight:650;letter-spacing:-.03em;font-variant-numeric:tabular-nums;margin:.1rem 0}
.soft{color:var(--soft);font-size:.92rem}.error{color:var(--bad);font-weight:550}
label{display:block;font-size:.9rem;font-weight:550;margin:.9rem 0 .3rem}
input[type=text]{width:100%;padding:.75rem .85rem;border:1px solid var(--line);border-radius:.65rem;
background:var(--bg);color:inherit;font:inherit;font-variant-numeric:tabular-nums}
.pair{display:grid;grid-template-columns:1fr 1fr;gap:.75rem}
button{width:100%;margin-top:1.25rem;padding:.85rem;border:0;border-radius:.65rem;background:var(--ink);
color:var(--card);font:inherit;font-weight:600;cursor:pointer}a{color:inherit}
:focus-visible{outline:2px solid var(--ink);outline-offset:2px}
table{width:100%;border-collapse:collapse;font-size:.95rem}td{padding:.55rem 0;border-top:1px solid var(--line);
vertical-align:top}td:last-child{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
tr:first-child td{border-top:0}.total td{font-weight:650}details{margin-top:1rem}summary{cursor:pointer}
code{font-size:.9em}
"""


def handle(fake, method: str, parts: list[str], form: dict) -> tuple[int, bytes, dict] | None:
    """Answers a hosted page, or None when the path is not one."""
    api = fake.api
    match parts:
        case ["checkout", cs_id]:

            def subscribe(card: str) -> str:
                session = fake._locked(api.complete_checkout, cs_id, card)
                return session["success_url"].replace("{CHECKOUT_SESSION_ID}", cs_id)

            return _act(fake, method, form, lambda error: _checkout(api, cs_id, error), subscribe)
        case ["portal", bps_id]:

            def save(card: str) -> None:
                fake._locked(api.replace_card, bps_id, card)

            return _act(fake, method, form, lambda error: _portal(api, bps_id, error, method == "POST"), save)
        case ["invoice", in_id, "pdf"]:
            with api.lock:
                invoice = _find(api, "invoice", in_id)
                disposition = f'attachment; filename="invoice-{invoice["number"]}.pdf"'
                return 200, pdf(invoice), {"Content-Type": "application/pdf", "Content-Disposition": disposition}
        case ["invoice", in_id]:

            def pay(card: str) -> None:
                fake._locked(api.pay_hosted_invoice, in_id, card)

            return _act(fake, method, form, lambda error: _invoice(api, in_id, error), pay)
    return None


def _act(fake, method: str, form: dict, page, pay) -> tuple[int, bytes, dict]:
    """Shows the page; on POST, first uses the card, and goes where pay says, if anywhere."""
    error = None
    status = 200
    if method == "POST":
        try:
            if target := pay(_card(form)):
                return 303, b"", {"Location": target}
        except StripeError as e:
            status, error = e.status, e.message
    with fake.api.lock:
        return status, page(error).encode(), {"Content-Type": "text/html; charset=utf-8"}


def _card(form: dict) -> str:
    number = "".join(c for c in form.get("number", "") if c.isdigit())
    if number not in CARD_NUMBERS:
        raise invalid("Use one of the test card numbers below. Real cards are never accepted here.")
    return CARD_NUMBERS[number][0]


def _find(api, kind: str, ident: str) -> dict:
    api._current = None
    api._tick()
    obj = api.store.get(ident, kind)
    if obj is None:
        raise StripeError(404, "This page does not exist.")
    return obj


def _checkout(api, cs_id: str, error: str | None) -> str:
    session = _find(api, "checkout.session", cs_id)
    back = _link(session["cancel_url"], "Go back")
    if session["status"] != "open":
        text = "Payment complete." if session["status"] == "complete" else "This page has expired."
        return _page("Checkout", f"<h1>{text}</h1>{back}")
    price = api.store.objects[session["_price"]]
    customer = api.store.objects[session["customer"]]
    amount, every = money(price["unit_amount"], price["currency"]), price["recurring"]["interval"]
    return _page(
        f"Subscribe to {api._name(price)}",
        f"""<h1>Subscribe to {escape(api._name(price))}</h1><p class="amount">{amount}</p>
        <p class="soft">per {every}, for {escape(customer["name"] or customer["email"] or "your business")}</p>
        <section>{_card_form(f"Pay {amount}", error)}
        <p class="soft">You will be charged {amount} every {every} until you cancel.</p></section>{back}""",
    )


def _portal(api, bps_id: str, error: str | None, posted: bool) -> str:
    session = _find(api, "billing_portal.session", bps_id)
    customer = api.store.objects[session["customer"]]
    mine = [s for s in api.store.all("subscription") if s["customer"] == customer["id"] and s["status"] not in ENDED]
    plans = "".join(
        f"<p>{escape(api._name(s['items']['data'][0]['price']))}, "
        f"{money(s['items']['data'][0]['price']['unit_amount'], s['currency'])} a month</p>"
        f'<p class="soft">{"Ends" if s["cancel_at_period_end"] else "Renews"} on '
        f"{date(s['items']['data'][0]['current_period_end'])}</p>"
        for s in mine
    )
    pm = customer["invoice_settings"]["default_payment_method"]
    card = api.store.objects[pm]["card"] if pm else None
    shown = f"{card['brand'].title()} ending in {card['last4']}" if card else "No card saved"
    invoices = [i for i in reversed(api.store.all("invoice")) if i["customer"] == customer["id"] and i["number"]]
    rows = "".join(
        f'<tr><td><a href="{escape(i["hosted_invoice_url"])}">{date(i["created"])}</a>'
        f'<br><span class="soft">{STATUS[i["status"]]}</span></td><td>{money(i["total"], i["currency"])}</td></tr>'
        for i in invoices[:12]
    )
    saved = "<p>Your new card is saved.</p>" if posted and not error else ""
    return _page(
        "Billing",
        f"""<h1>{escape(customer["name"] or customer["email"] or "Billing")}</h1>
        <section><h2>Plan</h2>{plans or '<p class="soft">No paid plan</p>'}</section>
        <section><h2>Card</h2><p>{escape(shown)}</p>{saved}
        <details{" open" if error else ""}><summary>Use another card</summary>{_card_form("Save card", error)}</details>
        </section><section><h2>Invoices</h2><table>{rows or "<tr><td>None yet</td><td></td></tr>"}</table></section>
        {_link(session["return_url"], "Back to J-Wallet")}""",
    )


def _invoice(api, in_id: str, error: str | None) -> str:
    invoice = _find(api, "invoice", in_id)
    lines = "".join(
        f"<tr><td>{escape(x['description'])}</td><td>{money(x['amount'], invoice['currency'])}</td></tr>"
        for x in invoice["lines"]["data"]
    )
    due = money(invoice["amount_due"], invoice["currency"])
    pay = f"<section>{_card_form(f'Pay {due}', error)}</section>" if invoice["status"] == "open" else ""
    pdf_link = _link(invoice["invoice_pdf"], "Download as PDF")
    return _page(
        f"Invoice {invoice['number'] or ''}",
        f"""<h1>Invoice {escape(invoice["number"] or "")}</h1><p class="amount">{due}</p>
        <p class="soft">{STATUS[invoice["status"]]}, issued {date(invoice["created"])}
        to {escape(invoice["customer_name"] or invoice["customer_email"] or "you")}</p>
        <section><table>{lines}<tr class="total"><td>Total</td>
        <td>{money(invoice["total"], invoice["currency"])}</td></tr></table></section>{pay}{pdf_link}""",
    )


def _card_form(action: str, error: str | None) -> str:
    cards = "".join(
        f"<tr><td><code>{' '.join(n[i : i + 4] for i in range(0, 16, 4))}</code></td><td>{what}</td></tr>"
        for n, (_, what) in CARD_NUMBERS.items()
    )
    alert = f'<p class="error" role="alert">{escape(error)}</p>' if error else ""
    return f"""<form method="post">{alert}<label for="number">Card number</label>
    <input type="text" id="number" name="number" inputmode="numeric" autocomplete="off"
    value="4242 4242 4242 4242" required>
    <div class="pair"><div><label for="expiry">Expiry</label>
    <input type="text" id="expiry" name="expiry" autocomplete="off" value="12 / 34" required></div>
    <div><label for="cvc">Security code</label>
    <input type="text" id="cvc" name="cvc" inputmode="numeric" autocomplete="off" value="123" required></div></div>
    <button>{escape(action)}</button></form>
    <details><summary class="soft">Test cards</summary><table>{cards}</table></details>"""


def _link(url: str | None, text: str) -> str:
    # Only web addresses: a javascript: return_url must not become a link.
    if not url or urllib.parse.urlsplit(url).scheme not in ("http", "https"):
        return ""
    return f'<p style="margin-top:1.25rem"><a href="{escape(url)}">{text}</a></p>'


def _page(title: str, body: str) -> str:
    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>{escape(title)}</title>
<style>{STYLE}</style></head><body><main>
<span class="test">Test mode, no real money</span>{body}</main></body></html>"""


def money(minor: int, currency: str) -> str:
    sign = "-" if minor < 0 else ""
    amount = f"{abs(minor) / 100:,.2f}"
    return f"{sign}${amount}" if currency == "usd" else f"{sign}{amount} {currency.upper()}"


def date(unix: int) -> str:
    t = time.gmtime(unix)
    return f"{t.tm_mday} {time.strftime('%B %Y', t)}"


def pdf(invoice: dict) -> bytes:
    """A one-page PDF of the invoice, written by hand: text in a standard font needs no library."""
    rows = [
        (22, 60, f"Invoice {invoice['number']}"),
        (11, 60, f"Issued {date(invoice['created'])}"),
        (11, 60, f"To {invoice['customer_name'] or invoice['customer_email'] or ''}"),
        (11, 60, ""),
    ]
    rows += [
        (11, 60, f"{money(x['amount'], invoice['currency']):>12}   {x['description']}")
        for x in invoice["lines"]["data"]
    ]
    rows += [
        (11, 60, ""),
        (14, 60, f"Total {money(invoice['total'], invoice['currency'])}"),
        (11, 60, f"{STATUS[invoice['status']]}. Test mode, no real money."),
    ]
    y, text = 780, []
    for size, x, line in rows:
        safe = line.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        text.append(f"BT /F1 {size} Tf {x} {y} Td ({safe}) Tj ET")
        y -= size + 12
    stream = "\n".join(text).encode("latin-1", "replace")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 5 0 R "
        b"/Resources << /Font << /F1 4 0 R >> >> >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        b"<< /Length %d >>\nstream\n%s\nendstream" % (len(stream), stream),
    ]
    out, offsets = bytearray(b"%PDF-1.4\n"), []
    for n, obj in enumerate(objects, 1):
        offsets.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (n, obj)
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    out += b"".join(b"%010d 00000 n \n" % o for o in offsets)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, xref)
    return bytes(out)
