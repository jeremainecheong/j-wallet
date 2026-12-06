"""The buyer side: one-time-code sign-in, KYC tiers and wallet limits, saved
cards, card payment lookups and Stripe Identity webhooks, attacked through
edge_api's GraphQL. Needs the sandbox flags stack.sh sets
(JWALLET_SHOW_SIGN_IN_CODES, JWALLET_ALLOW_DEMO_SIGNIN, test funding)."""

import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import buyer_token, graphql, wait_for

pytestmark = pytest.mark.usefixtures("edge")

START = "mutation($i: StartSignInInput!) { startSignIn(input: $i) { signInId devCode errors { code } } }"
VERIFY = "mutation($i: VerifySignInInput!) { verifySignIn(input: $i) { token viewer { id } created errors { code } } }"
VIEWER = "{ viewer { id email identity { tier } paymentMethods { id } wallet { available { amountMinor } } } }"


def race(n, fn):
    barrier = threading.Barrier(n)

    def go(i):
        barrier.wait()
        return fn(i)

    with ThreadPoolExecutor(max_workers=n) as ex:
        return list(ex.map(go, range(n)))


def email() -> str:
    return f"stress-{uuid.uuid4().hex[:12]}@example.com"


def start(address: str) -> dict:
    return graphql(START, {"i": {"email": address}}).json["data"]["startSignIn"]


def verify(sign_in_id: str, code: str) -> dict:
    return graphql(VERIFY, {"i": {"signInId": sign_in_id, "code": code}}).json["data"]["verifySignIn"]


def sign_in(address: str | None = None) -> tuple[str, str]:
    started = start(address or email())
    done = verify(started["signInId"], started["devCode"])
    assert done["token"], done
    return done["token"], done["viewer"]["id"]


def wrong(code: str) -> str:
    return f"{(int(code) + 1) % 1_000_000:06d}"


def codes(result) -> list[str]:
    return [e["code"] for e in result["errors"]]


def mutate(token, name, input_type, fields, i):
    q = f"mutation($i: {input_type}!) {{ {name}(input: $i) {{ {fields} errors {{ code }} }} }}"
    r = graphql(q, {"i": i}, token=token)
    assert r.status == 200 and r.json.get("data"), r
    return r.json["data"][name]


# --- one-time-code sign-in -------------------------------------------------------------


def test_guessing_a_code_is_cut_off_after_five_tries():
    started = start(email())
    results = race(30, lambda i: verify(started["signInId"], wrong(started["devCode"])))
    assert not any(r["token"] for r in results)
    invalid = [r for r in results if codes(r) == ["CODE_INVALID"]]
    assert len(invalid) <= 4, f"{len(invalid)} wrong guesses were checked"  # the fifth answers CODE_EXPIRED
    # The right code no longer works either: the code is spent.
    assert codes(verify(started["signInId"], started["devCode"])) == ["CODE_EXPIRED"]


def test_a_code_signs_in_once_however_often_it_is_raced():
    started = start(email())
    results = race(8, lambda i: verify(started["signInId"], started["devCode"]))
    tokens = [r["token"] for r in results if r["token"]]
    assert len(tokens) == 1, results
    assert codes(verify(started["signInId"], started["devCode"])) == ["CODE_EXPIRED"]


def test_code_requests_per_address_are_rate_limited():
    address = email()
    results = race(20, lambda i: start(address))
    issued = [r for r in results if r["signInId"]]
    assert 1 <= len(issued) <= 5, f"{len(issued)} codes issued in one burst"
    assert all(codes(r) == ["RATE_LIMITED"] for r in results if not r["signInId"])


def test_an_address_gets_no_more_codes_after_a_days_worth_of_wrong_guesses():
    address = email()
    for _ in range(4):  # 4 codes x 5 tries = the daily allowance of 20 wrong guesses
        started = start(address)
        for _ in range(5):
            assert not verify(started["signInId"], wrong(started["devCode"]))["token"]
    assert codes(start(address)) == ["RATE_LIMITED"]


def test_a_code_only_works_for_its_own_sign_in():
    a, b = start(email()), start(email())
    assert codes(verify(b["signInId"], a["devCode"])) == ["CODE_INVALID"] or a["devCode"] == b["devCode"]
    assert verify(a["signInId"], a["devCode"])["token"]


def test_email_variants_and_racing_first_sign_ins_make_one_account(db):
    address = email()
    first, second = start(f"  {address.upper()} "), start(address)
    results = race(2, lambda i: verify((first, second)[i]["signInId"], (first, second)[i]["devCode"]))
    ids = {r["viewer"]["id"] for r in results if r["token"]}
    assert len(ids) == 1, results
    (accounts,) = db.execute("SELECT count(*) FROM identity.buyer_accounts WHERE email = %s", (address,)).fetchone()
    assert accounts == 1


def test_demo_sign_in_cannot_take_over_an_email_account():
    _, buyer_id = sign_in()
    r = graphql("mutation($i: DemoSignInInput!) { demoSignIn(input: $i) { token } }", {"i": {"buyerId": buyer_id}})
    assert r.json["data"] is None or r.json["data"]["demoSignIn"] is None, r
    assert [e["extensions"]["code"] for e in r.json["errors"]] == ["FORBIDDEN"]


# --- other buyers' cards and payments ----------------------------------------------------


def save_card(token) -> str:
    saved = mutate(token, "savePaymentMethod", "SavePaymentMethodInput", "paymentMethod { id }",
                   {"stripePaymentMethodId": "pm_card_visa", "idempotencyKey": str(uuid.uuid4())})  # fmt: skip
    assert saved["paymentMethod"], saved
    return saved["paymentMethod"]["id"]


def top_up(token, amount, **card):
    return mutate(token, "topUpWallet", "TopUpWalletInput", "topup { id status } paymentAttempt { id }",
                  {"amountMinor": amount, "idempotencyKey": str(uuid.uuid4()), **card})  # fmt: skip


def test_another_buyers_saved_card_cannot_be_used_or_changed():
    token_a, _ = sign_in()
    card = save_card(token_a)
    token_b, _ = buyer_token()
    used = top_up(token_b, 1_000, savedPaymentMethodId=card)
    assert used["topup"] is None and used["errors"], used
    for name, input_type in (("setDefaultPaymentMethod", "SetDefaultPaymentMethodInput"),
                             ("removePaymentMethod", "RemovePaymentMethodInput")):  # fmt: skip
        changed = mutate(token_b, name, input_type, "paymentMethods { id }", {"id": card})
        assert codes(changed) == ["NOT_FOUND"], changed
    mine = graphql(VIEWER, token=token_a).json["data"]["viewer"]["paymentMethods"]
    assert [m["id"] for m in mine] == [card]


def test_card_payments_are_visible_to_their_buyer_only():
    token_a, _ = sign_in()
    started = top_up(token_a, 1_000, stripePaymentMethodId="pm_card_visa")
    attempt = started["paymentAttempt"]["id"]
    query = "query($id: ID!) { paymentAttempt(id: $id) { id status clientSecret } }"
    assert graphql(query, {"id": attempt}, token=token_a).json["data"]["paymentAttempt"]["id"] == attempt
    token_b, _ = buyer_token()
    assert graphql(query, {"id": attempt}, token=token_b).json["data"]["paymentAttempt"] is None
    topup = "query($id: ID!) { topup(id: $id) { id } }"
    assert graphql(topup, {"id": started["topup"]["id"]}, token=token_b).json["data"]["topup"] is None


# --- KYC tiers and wallet limits ------------------------------------------------------------


def balance(token) -> int:
    return int(graphql(VIEWER, token=token).json["data"]["viewer"]["wallet"]["available"]["amountMinor"])


def send(token, to, amount):
    return mutate(token, "sendMoney", "SendMoneyInput", "transferId",
                  {"toBuyerId": to, "amountMinor": amount, "idempotencyKey": str(uuid.uuid4())})  # fmt: skip


def fund(token, amount):
    funded = mutate(token, "addTestFunds", "AddTestFundsInput", "wallet { id }",
                    {"amountMinor": amount, "idempotencyKey": str(uuid.uuid4())})  # fmt: skip
    assert not funded["errors"], funded


def test_an_unverified_buyer_cannot_send_money():
    token, _ = sign_in()
    fund(token, 5_000)
    _, other = sign_in()
    assert codes(send(token, other, 100)) == ["VERIFICATION_REQUIRED"]
    assert balance(token) == 5_000


def test_racing_top_ups_stay_inside_the_unverified_window(db):
    token, buyer = sign_in()
    results = race(8, lambda i: top_up(token, 10_000, stripePaymentMethodId="pm_card_bypassPending"))
    accepted = [r for r in results if r["topup"]]
    assert len(accepted) <= 2, f"{len(accepted)} top-ups of 100.00 accepted under a 250.00 window"
    assert all(codes(r) == ["LIMIT_EXCEEDED"] for r in results if not r["topup"]), results
    assert wait_for(lambda: balance(token) == 10_000 * len(accepted), timeout=90), balance(token)


def basic(token):
    profile_input = {"firstName": "Ada", "lastName": "Stress", "country": "US", "idempotencyKey": str(uuid.uuid4())}
    profile = mutate(token, "submitBuyerProfile", "SubmitBuyerProfileInput", "identity { tier }", profile_input)
    assert profile["identity"]["tier"] == "BASIC", profile


def test_racing_sends_stay_inside_the_basic_tier_window():
    token, _ = sign_in()
    basic(token)
    fund(token, 200_000)
    recipient, other = sign_in()
    basic(recipient)  # so the recipient may hold what arrives
    results = race(8, lambda i: send(token, other, 30_000))
    sent = [r for r in results if r["transferId"]]
    assert 1 <= len(sent) <= 3, f"{len(sent)} sends of 300.00 under a 1,000.00 window"
    assert all(codes(r) == ["LIMIT_EXCEEDED"] for r in results if not r["transferId"]), results
    assert balance(token) == 200_000 - 30_000 * len(sent)
    assert balance(recipient) == 30_000 * len(sent)
    assert codes(send(token, other, 60_000)) == ["LIMIT_EXCEEDED"]  # over the 500.00 per-send cap


def test_sends_cannot_push_a_recipient_past_their_balance_cap():
    token, _ = sign_in()
    basic(token)
    fund(token, 100_000)
    recipient, other = sign_in()  # UNVERIFIED: holds at most 250.00
    results = race(6, lambda i: send(token, other, 10_000))
    sent = [r for r in results if r["transferId"]]
    assert len(sent) <= 2, f"recipient got {len(sent)} x 100.00 under a 250.00 cap"
    assert balance(recipient) == 10_000 * len(sent) <= 25_000


# --- Stripe Identity webhooks --------------------------------------------------------------


def send_by_email(token, i):
    return mutate(token, "sendMoney", "SendMoneyInput", "transferId", {"amountMinor": 10_000, **i})


def test_sending_by_email_reaches_only_a_real_other_account():
    me = email()
    token, my_id = sign_in(me)
    basic(token)
    fund(token, 100_000)
    their_email = email()
    recipient, _ = sign_in(their_email)
    basic(recipient)

    def key():
        return {"idempotencyKey": str(uuid.uuid4())}

    assert not send_by_email(token, {"toEmail": f" {me.upper()} ", **key()})["transferId"]  # myself
    assert codes(send_by_email(token, {"toEmail": email(), **key()})) == ["NOT_FOUND"]
    assert not send_by_email(token, {"toEmail": "not-an-email", **key()})["transferId"]
    assert not send_by_email(token, {"toEmail": their_email, "toBuyerId": my_id, **key()})["transferId"]
    assert balance(token) == 100_000

    # One key raced from many tabs moves the money once.
    replay = {"toEmail": their_email.upper(), **key()}
    results = race(8, lambda i: send_by_email(token, replay))
    assert len({r["transferId"] for r in results if r["transferId"]}) == 1, results
    assert balance(token) == 90_000
    assert balance(recipient) == 10_000


def test_sign_in_does_not_say_whether_an_address_has_an_account():
    known = email()
    sign_in(known)
    q = "mutation($i: StartSignInInput!) { startSignIn(input: $i) { existingAccount errors { code } } }"
    answers = [graphql(q, {"i": {"email": a}}).json["data"]["startSignIn"] for a in (known, email())]
    assert answers[0] == answers[1] == {"existingAccount": False, "errors": []}


def test_send_by_email_cannot_be_used_to_find_accounts():
    real = email()
    sign_in(real)
    unverified, _ = sign_in()
    for address in (real, email()):
        assert codes(send_by_email(unverified, {"toEmail": address, "idempotencyKey": str(uuid.uuid4())})) == [
            "VERIFICATION_REQUIRED"
        ]

    sender, _ = sign_in()
    basic(sender)
    fund(sender, 50_000)
    for _ in range(10):
        assert codes(send_by_email(sender, {"toEmail": email(), "idempotencyKey": str(uuid.uuid4())})) == ["NOT_FOUND"]
    # After a day's worth of misses even a real address gets no answer.
    assert codes(send_by_email(sender, {"toEmail": real, "idempotencyKey": str(uuid.uuid4())})) == ["RATE_LIMITED"]
    assert balance(sender) == 50_000


def test_forged_identity_webhooks_change_nothing(fake):
    token, _ = sign_in()
    import json
    import urllib.request

    body = json.dumps({"id": f"evt_{uuid.uuid4().hex}", "type": "identity.verification_session.verified",
                       "data": {"object": {"id": "vs_forged", "status": "verified"}}}).encode()  # fmt: skip
    req = urllib.request.Request("http://127.0.0.1:4010/stripe/webhooks", data=body, method="POST",
                                 headers={"Content-Type": "application/json",
                                          "Stripe-Signature": f"t={int(time.time())},v1={'0' * 64}"})  # fmt: skip
    try:
        status = urllib.request.urlopen(req, timeout=5).status
    except urllib.error.HTTPError as e:
        status = e.code
    assert status == 400
    assert graphql(VIEWER, token=token).json["data"]["viewer"]["identity"]["tier"] == "UNVERIFIED"


def test_replayed_and_shuffled_identity_events_settle_on_verified(db, fake):
    token, buyer = sign_in()
    basic(token)
    started = mutate(token, "startIdentityVerification", "StartIdentityVerificationInput", "url",
                     {"idempotencyKey": str(uuid.uuid4())})  # fmt: skip
    assert started["url"], started
    vs = started["url"].rstrip("/").split("/")[-1].split("?")[0]
    fake.control("POST", f"identity/{vs}/finish", {"outcome": "verified"})
    fake.control("POST", "webhooks/flush", {"timeout": 30})

    def tier():
        return graphql(VIEWER, token=token).json["data"]["viewer"]["identity"]["tier"]

    assert wait_for(lambda: tier() == "VERIFIED", timeout=90), tier()
    events = [r[0] for r in db.execute(
        "SELECT stripe_event_id FROM integration.stripe_events WHERE object_id = %s", (vs,)).fetchall()]  # fmt: skip
    assert events
    for event_id in events:
        fake.control("POST", "webhooks/replay", {"event_id": event_id, "times": 3, "shuffle": True})
    fake.control("POST", "webhooks/flush", {"timeout": 30})
    time.sleep(3)
    assert tier() == "VERIFIED"
    (checks,) = db.execute("SELECT count(*) FROM identity.verification_checks WHERE buyer_id = %s",
                           (buyer,)).fetchone()  # fmt: skip
    assert checks == 1
