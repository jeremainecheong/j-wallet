"""The hosted links: a page for a browser, done at once for a script that follows them."""

import urllib.error
import urllib.parse
import urllib.request

import pytest

BROWSER = "text/html,application/xhtml+xml,*/*;q=0.8"


class _Stay(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def visit(url, accept=BROWSER):
    """(status, body, Location) without following the redirect."""
    try:
        with urllib.request.build_opener(_Stay).open(urllib.request.Request(url, headers={"Accept": accept})) as r:
            return r.status, r.read().decode(), None
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode(), e.headers["Location"]


@pytest.fixture
def account(client):
    profile = {"name": "Bean & <Co>"}
    _, acct = client.stripe("POST", "/v1/accounts", {"type": "express", "business_profile": profile})
    return acct["id"]


def link(client, account, return_url="http://shop.test/back?a=1&b=2"):
    body = {"account": account, "type": "account_onboarding", "return_url": return_url, "refresh_url": "http://x/"}
    return client.stripe("POST", "/v1/account_links", body)[1]["url"]


def enabled(client, account):
    return client.stripe("GET", f"/v1/accounts/{account}")[1]["charges_enabled"]


def test_onboarding_shows_a_page_and_finishes_when_submitted(client, account):
    url = link(client, account)
    status, page, _ = visit(url)
    assert status == 200 and "Verify your business" in page
    assert "Bean &amp; &lt;Co&gt;" in page and "<Co>" not in page
    assert not enabled(client, account)

    status, _, back = visit(f"{url}&outcome=submitted")
    assert (status, back) == (302, "http://shop.test/back?a=1&b=2")
    assert enabled(client, account)
    assert "You are all set" in visit(url)[1]


def test_a_script_following_the_onboarding_link_finishes_at_once(client, account):
    assert visit(link(client, account), accept="*/*")[0] == 302
    assert enabled(client, account)


def test_only_web_addresses_become_links(client, account):
    assert "href" not in visit(link(client, account, "javascript:alert(1)"))[1]


def test_identity_page_can_fail_then_pass(client):
    body = {"type": "document", "return_url": "http://shop.test/verify"}
    _, session = client.stripe("POST", "/v1/identity/verification_sessions", body)
    url = session["url"]
    assert "Confirm it is you" in visit(url)[1]
    assert visit(f"{url}?document=passport&outcome=document_expired")[2] == "http://shop.test/verify"
    assert "has expired. Try another one." in visit(url)[1]
    assert visit(f"{url}?outcome=verified")[0] == 302
    assert "This check is finished" in visit(url)[1]
