import pytest


def _session(client, **extra):
    body = {
        "type": "document",
        "metadata": {"jwallet_check_id": "c_1", "jwallet_workflow_id": "buyer-verification-c_1"},
        "options": {"document": {"require_matching_selfie": True}},
        "return_url": "http://x/back",
        **extra,
    }
    _, session = client.stripe("POST", "/v1/identity/verification_sessions", body, idempotency_key="c_1:session")
    return session


def test_new_session_waits_for_input_with_a_hosted_url(client):
    session = _session(client)
    assert session["id"].startswith("vs_") and session["object"] == "identity.verification_session"
    assert session["status"] == "requires_input" and session["last_error"] is None
    assert "/_fake/identity/" in session["url"]
    assert session["metadata"]["jwallet_check_id"] == "c_1"
    # A retried create with the same key returns the same session.
    assert _session(client)["id"] == session["id"]
    _, read = client.stripe("GET", f"/v1/identity/verification_sessions/{session['id']}")
    assert read["id"] == session["id"]


def test_passing_check_sends_processing_then_verified(client, receiver):
    session = _session(client)
    receiver.wait_for(1)  # created
    verified = client.control("POST", f"identity/{session['id']}/finish", {"outcome": "verified"})
    assert verified["status"] == "verified" and verified["url"] is None
    events = receiver.wait_for(3)
    assert [e["type"] for e in events[1:]] == [
        "identity.verification_session.processing",
        "identity.verification_session.verified",
    ]
    assert events[-1]["data"]["object"]["metadata"]["jwallet_workflow_id"] == "buyer-verification-c_1"


def test_failed_check_asks_for_input_again_and_can_then_pass(client):
    session = _session(client)
    failed = client.control("POST", f"identity/{session['id']}/finish", {"outcome": "document_expired"})
    assert failed["status"] == "requires_input"
    assert failed["last_error"]["code"] == "document_expired" and failed["url"]
    assert client.control("POST", f"identity/{session['id']}/finish", {})["status"] == "verified"


def test_unknown_outcome_and_finished_sessions_are_refused(client):
    session = _session(client)
    with pytest.raises(Exception, match="outcome"):
        client.control("POST", f"identity/{session['id']}/finish", {"outcome": "approved"})
    client.control("POST", f"identity/{session['id']}/finish", {})
    with pytest.raises(Exception, match="verified"):
        client.control("POST", f"identity/{session['id']}/finish", {})


def test_cancel_only_while_waiting_for_input(client):
    session = _session(client)
    _, canceled = client.stripe("POST", f"/v1/identity/verification_sessions/{session['id']}/cancel", {})
    assert canceled["status"] == "canceled" and canceled["url"] is None
