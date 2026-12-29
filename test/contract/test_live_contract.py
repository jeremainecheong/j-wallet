"""The published API description held against a running stack.

Request specs in edge_api check the same thing with core replaced by doubles.
Here every answer comes from the real services, called through the Python
client library, and every webhook is a real signed delivery. A field that the
description does not name fails, and so does an operation nobody calls.

Needs a stack with keys (test/stress/README.md), then:

    set -a; . /tmp/stress/env; set +a
    cd python && uv run --with jsonschema --with ../sdks/python pytest ../test/contract -v
"""

import json
import os
import re
import socket
import threading
import time
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator
from jwallet import APIError, ConflictError, InvalidRequestError, JWallet, NotFoundError, webhooks

DOCUMENT = json.loads((Path(__file__).resolve().parents[2] / "web/public/openapi.json").read_text())
EDGE = os.environ.get("STRESS_EDGE_URL", "http://127.0.0.1:3001")
KEYS = [os.environ.get("STRESS_MERCHANT_KEY_A"), os.environ.get("STRESS_MERCHANT_KEY_B")]
OPERATIONS = {op["operationId"] for item in DOCUMENT["paths"].values() for op in item.values() if "operationId" in op}


def reachable() -> bool:
    url = urllib.parse.urlparse(EDGE)
    with socket.socket() as probe:
        probe.settimeout(1)
        return probe.connect_ex((url.hostname, url.port or 80)) == 0


pytestmark = pytest.mark.skipif(not all(KEYS) or not reachable(), reason="needs a running stack and two merchant keys")


def close(node):
    """Every described object closed: clients must ignore unknown fields, but here they are mistakes."""
    if isinstance(node, list):
        return [close(item) for item in node]
    if not isinstance(node, dict):
        return node
    closed = {name: close(value) for name, value in node.items()}
    if node.get("type") == "object" and "properties" in node:
        closed["additionalProperties"] = False
    return closed


CLOSED = close(DOCUMENT)


def problems(schema: dict, value) -> list[str]:
    validator = Draft202012Validator({**schema, "components": CLOSED["components"]})
    return [f"{'/'.join(map(str, e.absolute_path))}: {e.message}" for e in validator.iter_errors(value)]


def checked(key: str, seen: set) -> JWallet:
    """A client that checks each answer before handing it over."""
    client = JWallet(api_key=key, base_url=EDGE, max_retries=6)
    send = client.orders._http._send

    def checking(request):
        status, headers, raw = send(request)
        path, method = urllib.parse.urlparse(request.full_url).path, request.get_method().lower()
        template = min(
            (t for t in CLOSED["paths"] if re.fullmatch(re.sub(r"\{\w+\}", "[^/]+", t), path)),
            key=lambda t: t.count("{"),
        )
        operation = CLOSED["paths"][template][method]
        response = operation["responses"].get(str(status))
        assert response, f"{operation['operationId']} does not document status {status}"
        if "$ref" in response:
            response = CLOSED["components"]["responses"][response["$ref"].rsplit("/", 1)[1]]
        found = problems(response["content"]["application/json"]["schema"], json.loads(raw))
        assert not found, f"{operation['operationId']} {status}: {found}\n{raw.decode()}"
        if status < 300:
            seen.add(operation["operationId"])
        return status, headers, raw

    client.orders._http._send = checking
    return client


@pytest.fixture(scope="module")
def seen():
    return set()


@pytest.fixture(scope="module")
def jwallet(seen):
    client = checked(KEYS[0], seen)
    client.account.create_onboarding_link(legal_name="Contract Shop", support_email="help@shop.example")
    wait_for(lambda: client.account.retrieve()["charges_enabled"])
    return client


@pytest.fixture(scope="module")
def inbox(jwallet):
    """A webhook endpoint and everything it receives."""
    received = []

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"]))
            received.append((body, self.headers["JWallet-Signature"]))
            self.send_response(200)
            self.end_headers()

        def log_message(self, *args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    endpoint = jwallet.webhook_endpoints.create(url=f"http://127.0.0.1:{server.server_port}/hooks")
    yield endpoint, received
    jwallet.webhook_endpoints.disable(endpoint["id"])
    server.shutdown()


def wait_for(ready, seconds=20):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if result := ready():
            return result
        time.sleep(0.3)
    pytest.fail(f"nothing after {seconds} seconds")


def paid(jwallet, amount=2500, intent="capture", card="pm_card_visa", until=("captured",)):
    order = jwallet.orders.create(amount=amount, currency="usd", intent=intent, merchant_reference="contract")
    jwallet.orders.confirm(order["id"], payment_method=card)
    wait_for(lambda: jwallet.orders.retrieve_card_payment(order["id"])["status"] in until)
    return order


def test_orders_and_refunds(jwallet, inbox):
    order = jwallet.orders.create(amount=2500, currency="usd", return_url="https://shop.example/thanks?cart=1")
    assert order["checkout_url"].endswith(order["id"])
    assert jwallet.orders.retrieve(order["id"]) == order

    done = paid(jwallet, until=("captured",))
    wait_for(lambda: jwallet.orders.retrieve(done["id"])["status"] == "completed")
    refund = jwallet.refunds.create(done["id"], amount=500, reason="requested_by_customer")
    wait_for(lambda: jwallet.refunds.retrieve(refund["id"])["status"] == "succeeded")
    assert [r["id"] for r in jwallet.refunds.list(done["id"])["data"]] == [refund["id"]]


def test_payment_links(jwallet, inbox):
    link = jwallet.payment_links.create(title="Contract mug", currency="usd", amount=1800, quantity=3)
    assert jwallet.payment_links.retrieve(link["id"])["title"] == "Contract mug"
    assert jwallet.payment_links.update(link["id"], active=False)["active"] is False
    assert link["id"] in [each["id"] for each in jwallet.payment_links.list(limit=10)["data"]]


def test_invoices(jwallet, inbox):
    lines = [{"name": "Hanging basket", "quantity": "2.5", "price": 4000, "tax_rate": "none"}]
    draft = jwallet.invoices.create({"customer_name": "Contract Cafe", "lines": lines, "part_payments": True})
    assert (draft["status"], draft["total"], draft["url"]) == ("draft", 10_000, None)
    assert jwallet.invoices.update(draft["id"], {"note": "Thank you"})["lines"] == draft["lines"]
    sent = jwallet.invoices.send(draft["id"], email=False)
    assert sent["number"] and sent["url"]
    owed = jwallet.invoices.record_payment(sent["id"], amount=2500, method="cash")
    assert (owed["status"], owed["amount_remaining"]) == ("part_paid", 7500)
    assert jwallet.invoices.remove_payment(sent["id"], owed["payments"][0]["id"])["amount_paid"] == 0
    with pytest.raises(InvalidRequestError):
        jwallet.invoices.remind(sent["id"])  # it has no email address
    assert jwallet.invoices.cancel(sent["id"])["status"] == "cancelled"
    assert jwallet.invoices.retrieve(sent["id"])["number"] == sent["number"]

    quote = jwallet.invoices.create({"kind": "quote", "customer_name": "Contract Cafe", "lines": lines})
    assert quote["id"] in [each["id"] for each in jwallet.invoices.list(kind="quote", search="contract cafe")["data"]]
    jwallet.invoices.discard(quote["id"])

    reached = jwallet.invoices.create(
        {"customer_name": "Contract Cafe", "customer_email": "cafe@shop.example", "lines": lines}
    )
    jwallet.invoices.send(reached["id"])
    with pytest.raises(ConflictError) as too_soon:
        jwallet.invoices.remind(reached["id"])
    assert too_soon.value.code == "invoice_reminded_recently"


def test_authorize_then_capture_or_void(jwallet, inbox):
    kept, released = (paid(jwallet, intent="authorize", until=("authorized",)) for _ in range(2))
    jwallet.orders.capture(kept["id"])
    jwallet.orders.void(released["id"])
    wait_for(lambda: jwallet.orders.retrieve(kept["id"])["status"] == "completed")
    wait_for(lambda: jwallet.orders.retrieve(released["id"])["status"] == "voided")


def test_declined_card(jwallet, inbox):
    order = jwallet.orders.create(amount=900, currency="usd")
    jwallet.orders.confirm(order["id"], payment_method="pm_card_chargeDeclined")
    payment = wait_for(lambda: (p := jwallet.orders.retrieve_card_payment(order["id"]))["status"] == "declined" and p)
    assert payment["failure_code"]


def test_disputes(jwallet, inbox):
    for _ in range(2):
        paid(jwallet, card="pm_card_createDispute", until=("captured",))
    first, second = wait_for(
        lambda: (
            len(found := [d for d in jwallet.disputes.list()["data"] if d["status"] == "needs_response"]) >= 2
            and found[:2]
        )
    )
    jwallet.disputes.retrieve(first["id"])
    jwallet.disputes.update(first["id"], evidence={"product_description": "A blue mug"}, submit=True)
    jwallet.disputes.close(second["id"])


def test_money_reads(jwallet):
    jwallet.balance.retrieve()
    jwallet.balance.retrieve(currency="usd")
    jwallet.holds.list()
    for payout in jwallet.payouts.list(limit=3)["data"]:
        whole = jwallet.payouts.retrieve(payout["id"])
        lines = list(jwallet.payouts.list_all_transactions(payout["id"], limit=2))
        assert whole["reconciled"]
        assert sum(line["net"] for line in lines) == payout["amount"]


def test_paging(jwallet):
    page = jwallet.orders.list(limit=2)
    after = jwallet.orders.list(limit=2, starting_after=page["data"][-1]["id"])
    assert not {o["id"] for o in page["data"]} & {o["id"] for o in after["data"]}

    other = checked(KEYS[1], set())
    for resource in (jwallet.orders, jwallet.payouts, jwallet.disputes):
        for bad in ("nonsense", str(uuid.uuid4())):
            with pytest.raises(InvalidRequestError) as refused:
                resource.list(starting_after=bad)
            assert refused.value.param == "starting_after"
    with pytest.raises(InvalidRequestError):
        other.orders.list(starting_after=page["data"][0]["id"])


def test_refusals(jwallet):
    with pytest.raises(NotFoundError):
        jwallet.orders.retrieve(str(uuid.uuid4()))
    with pytest.raises(InvalidRequestError) as refused:
        jwallet.orders.create(amount=100, currency="usd", return_url="javascript:alert(1)")
    assert refused.value.param == "return_url"
    unpaid = jwallet.orders.create(amount=100, currency="usd")
    with pytest.raises(ConflictError):
        jwallet.orders.capture(unpaid["id"])
    key = str(uuid.uuid4())
    first = jwallet.orders.create(amount=100, currency="usd", idempotency_key=key)
    assert jwallet.orders.create(amount=100, currency="usd", idempotency_key=key)["id"] == first["id"]
    with pytest.raises(APIError) as reused:
        jwallet.orders.create(amount=101, currency="usd", idempotency_key=key)
    assert reused.value.type == "idempotency_error"


def test_webhooks_match_their_description(jwallet, inbox):
    """Runs after the walks above, so it checks the events they caused."""
    endpoint, received = inbox
    catalogue = DOCUMENT["x-events"]
    expected = {
        "order.created", "order.completed", "order.voided",
        "payment.authorized", "payment.succeeded", "payment.failed", "payment.voided",
        "refund.succeeded", "dispute.created", "dispute.closed",
    }  # fmt: skip

    def arrived():
        return {json.loads(body)["type"] for body, _ in received}

    wait_for(lambda: expected <= arrived() or None, 40)
    for body, header in list(received):
        event = webhooks.construct_event(body, header, endpoint["secret"])
        found = problems(CLOSED["components"]["schemas"]["Event"], {**event, "data": {}})
        found += problems({"$ref": f"#/components/schemas/{catalogue[event['type']]['data']}"}, event["data"])
        assert not found, f"{event['type']}: {found}\n{body.decode()}"

    jwallet.webhook_endpoints.list()
    jwallet.webhook_endpoints.retrieve(endpoint["id"])
    delivery = jwallet.webhook_endpoints.list_deliveries(endpoint["id"], limit=1)["data"][0]
    jwallet.webhook_endpoints.resend(endpoint["id"], event_id=delivery["event"])

    test = jwallet.webhook_endpoints.send_test(endpoint["id"], event_type="refund.failed")
    assert test["test_event"]

    def answered():
        found = jwallet.webhook_endpoints.retrieve_delivery(endpoint["id"], test["event"])
        return found if found["status"] == "succeeded" else None

    detail = wait_for(answered, 20)
    assert json.loads(detail["body"])["test_event"] is True
    assert detail["attempt_log"][0]["response_status"] == 200
    assert jwallet.webhook_endpoints.resend_failed(endpoint["id"])["count"] == 0


def test_every_operation_was_answered(seen):
    """Two of them need a payout, which the daily schedule makes, and a reminder waits a day after sending."""
    later = {"retrievePayout", "listPayoutTransactions", "remindInvoice"}
    assert OPERATIONS - seen - later == {"disableWebhookEndpoint"}
