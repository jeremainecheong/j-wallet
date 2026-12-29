"""The hosted pages a person sees in a browser: business onboarding and identity checks.

Each page is a form that comes back to the same URL with ``?outcome=``, which is what does the work, so
the pages hold no state. What a person types is never sent: the fields only make the steps visible.
"""

from html import escape

STYLE = """
:root { color-scheme: light dark; --bg:#f4f4f4; --card:#fff; --ink:#111; --soft:#6b6b6b;
  --line:#e2e2e2; --field:#fafafa }
@media (prefers-color-scheme: dark) {
  :root { --bg:#0a0a0a; --card:#161616; --ink:#f4f4f4; --soft:#a0a0a0;
    --line:#2c2c2c; --field:#1e1e1e }
}
* { box-sizing: border-box }
body { margin:0; min-height:100dvh; display:grid; place-items:center; padding:24px 16px; background:var(--bg);
  color:var(--ink); font:15px/1.5 ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif }
main { width:100%; max-width:460px; background:var(--card); border-radius:28px; overflow:hidden;
  box-shadow:0 1px 2px rgb(0 0 0/.06), 0 24px 60px -24px rgb(0 0 0/.25) }
header { background:#0b0b0b; color:#fff; padding:26px 28px 28px }
header p { margin:0; color:#b5b5b5; font-size:13px }
h1 { margin:18px 0 4px; font-size:26px; line-height:1.15; letter-spacing:-.03em; font-weight:650 }
form, section { padding:24px 28px 28px; display:grid; gap:18px }
fieldset { border:0; margin:0; padding:0; display:grid; gap:12px; min-width:0 }
legend { padding:0 0 10px; font-size:12px; font-weight:650; letter-spacing:.1em;
  text-transform:uppercase; color:var(--soft) }
label { display:grid; gap:6px; font-size:13px; font-weight:550 }
input[type=text], input[type=email] { width:100%; height:42px; padding:0 12px; border:1px solid var(--line);
  border-radius:12px; background:var(--field); color:inherit; font:inherit }
.row { display:grid; grid-template-columns:1fr 1fr; gap:12px }
.pick { display:flex; align-items:center; gap:12px; padding:13px 14px; border:1px solid var(--line);
  border-radius:14px; font-size:15px; cursor:pointer }
.pick:has(:checked) { border-color:var(--ink); box-shadow:inset 0 0 0 1px var(--ink) }
input[type=radio] { accent-color:var(--ink); width:16px; height:16px; margin:0 }
button, a.button { display:grid; place-items:center; width:100%; min-height:48px; padding:0 18px; border:0;
  border-radius:999px; background:var(--ink); color:var(--card); font:inherit; font-weight:600;
  text-decoration:none; cursor:pointer }
button.quiet, a.quiet { background:transparent; color:var(--ink); border:1px solid var(--line) }
:focus-visible { outline:3px solid #8f8f8f; outline-offset:2px }
.actions { display:grid; gap:10px }
.note { margin:0; color:var(--soft); font-size:13px; text-align:center }
.alert { margin:0; padding:12px 14px; border-radius:14px; background:var(--field);
  border:1px solid var(--line); font-size:14px }
"""


def _page(title: str, lead: str, body: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escape(title)}</title>
<style>{STYLE}</style>
</head>
<body>
<main>
<header><p>Secure verification, test mode</p><h1>{escape(title)}</h1><p>{escape(lead)}</p></header>
{body}
</main>
</body>
</html>
"""


def _back(url: str, label: str, quiet: bool = True) -> str:
    # The address comes from the query string, so only a web address becomes a link.
    if not url.startswith(("https://", "http://")):
        return ""
    return f'<a class="button{" quiet" if quiet else ""}" href="{escape(url)}">{label}</a>'


def _finished(title: str, lead: str, return_url: str) -> str:
    done = _back(return_url, "Continue", quiet=False) or '<p class="note">You can close this page.</p>'
    return _page(title, lead, f"<section>{done}</section>")


def onboarding(account: dict, return_url: str) -> str:
    """Review the business, its representative and its bank account, then submit."""
    if account["charges_enabled"] and account["payouts_enabled"]:
        return _finished("You are all set", "Your business is verified and can take payments.", return_url)
    name = account["business_profile"].get("name") or "Your business"
    fields = f"""<form method="get">
<input type="hidden" name="return_url" value="{escape(return_url)}">
<fieldset><legend>Business</legend>
<label>Registered name<input type="text" value="{escape(name)}" autocomplete="off"></label>
<div class="row">
<label>Country<input type="text" value="{escape(account["country"])}" readonly></label>
<label>Registration number<input type="text" value="00-0000000" autocomplete="off"></label>
</div></fieldset>
<fieldset><legend>Representative</legend>
<div class="row">
<label>First name<input type="text" value="Jenny" autocomplete="off"></label>
<label>Last name<input type="text" value="Rosen" autocomplete="off"></label>
</div>
<label>Email<input type="email" value="{escape(account["email"] or "jenny@example.com")}" autocomplete="off"></label>
</fieldset>
<fieldset><legend>Payouts</legend>
<label>Bank account<input type="text" value="Test bank, account ending 6789" readonly></label>
</fieldset>
<div class="actions">
<button name="outcome" value="submitted">Agree and submit</button>
{_back(return_url, "Finish later")}
</div>
<p class="note">Example details are filled in for you. Nothing you type here is sent or kept.</p>
</form>"""
    return _page("Verify your business", f"{name} needs this once before it can take payments.", fields)


def identity(session: dict) -> str:
    """Choose a document, then submit it: a good one, or one that is refused."""
    return_url = session["return_url"] or ""
    if session["status"] != "requires_input":
        return _finished("This check is finished", "There is nothing more to do here.", return_url)
    error = session["last_error"]
    problem = f'<p class="alert" role="alert">{escape(error["reason"])} Try another one.</p>' if error else ""
    options = "".join(
        f'<label class="pick"><input type="radio" name="document" value="{value}"{checked}>{label}</label>'
        for value, label, checked in (
            ("passport", "Passport", " checked"),
            ("driving_license", "Driving licence", ""),
            ("id_card", "Identity card", ""),
        )
    )
    fields = f"""<form method="get">{problem}
<fieldset><legend>Choose a document</legend>{options}</fieldset>
<div class="actions">
<button name="outcome" value="verified">Submit document and selfie</button>
<button class="quiet" name="outcome" value="document_expired">Submit an expired document</button>
<button class="quiet" name="outcome" value="selfie_face_mismatch">Submit someone else's selfie</button>
{_back(return_url, "Not now")}
</div>
<p class="note">No camera and no upload: pick how the check should go.</p>
</form>"""
    return _page("Confirm it is you", "A photo document and a selfie. It takes about a minute.", fields)
