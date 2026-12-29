import json
import logging
import sys
import urllib.error
import urllib.request

import pytest
from jwallet_common import admin, logs
from jwallet_monitor.metrics import Sample, render


def test_logs_are_json_with_secrets_and_addresses_masked():
    formatter = logs.JsonFormatter("recon")
    try:
        raise RuntimeError("cannot reach postgresql://core:hunter2@db for ann@example.com")
    except RuntimeError:
        record = logging.LogRecord("x", logging.WARNING, "", 0, "key %s refused", ("sk_test_abc123",), sys.exc_info())
    text = formatter.format(record)
    assert json.loads(text)["message"] == "key [redacted] refused"
    assert json.loads(text)["level"] == "warn"
    for secret in ("hunter2", "ann@", "abc123"):
        assert secret not in text


def test_render_keeps_large_amounts_exact_and_escapes_labels():
    text = render([Sample("money", 9007199254740993, {"cur": 'a"b'})], {"money": "Money"})
    assert text == '# HELP money Money\n# TYPE money gauge\nmoney{cur="a\\"b"} 9007199254740993\n'


def test_admin_server_answers_probes():
    server = admin.start(0, metrics=lambda: "up 1\n", ready=lambda: False, host="127.0.0.1")
    base = f"http://127.0.0.1:{server.server_port}"
    assert urllib.request.urlopen(f"{base}/metrics").read() == b"up 1\n"
    assert urllib.request.urlopen(f"{base}/healthz").status == 200
    with pytest.raises(urllib.error.HTTPError, match="503"):
        urllib.request.urlopen(f"{base}/readyz")
    server.shutdown()
