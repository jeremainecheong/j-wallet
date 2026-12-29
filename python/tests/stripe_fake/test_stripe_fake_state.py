"""A state file carries everything over to the next process."""

from stripe_fake import FakeStripe
from stripe_fake.client import FakeClient


def test_restart_keeps_objects_replays_and_due_work(tmp_path):
    state = tmp_path / "state"
    payment = {"amount": 5000, "currency": "usd", "payment_method": "pm_card_visa", "confirm": "true"}
    hold = payment | {"capture_method": "manual"}
    with FakeStripe(port=0, state_file=state) as fake:
        client = FakeClient(fake.url)
        _, paid = client.stripe("POST", "/v1/payment_intents", payment, idempotency_key="k1")
        _, held = client.stripe("POST", "/v1/payment_intents", hold)
        client.close()
        fake.save()

    with FakeStripe(port=0, state_file=state) as fake:
        assert fake.restored
        client = FakeClient(fake.url)
        assert client.stripe("GET", f"/v1/payment_intents/{paid['id']}")[1]["status"] == "succeeded"
        # The same key answers with the first payment instead of charging again.
        assert client.stripe("POST", "/v1/payment_intents", payment, idempotency_key="k1")[1]["id"] == paid["id"]
        # New ids do not repeat old ones, and the hold still expires.
        assert client.stripe("POST", "/v1/payment_intents", payment)[1]["id"] not in (paid["id"], held["id"])
        client.control("POST", "clock/advance", {"days": 8})
        assert client.stripe("GET", f"/v1/payment_intents/{held['id']}")[1]["status"] == "canceled"
        assert client.stripe("GET", "/v1/balance")[1]["available"][0]["amount"] > 0
        client.close()


def test_unreadable_state_is_set_aside(tmp_path):
    state = tmp_path / "state"
    state.write_bytes(b"not a state")
    with FakeStripe(port=0, state_file=state) as fake:
        assert not fake.restored
    assert (tmp_path / "state.unreadable").exists()
