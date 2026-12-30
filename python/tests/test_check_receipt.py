"""web/public/check-receipt.py: what people run who trust neither jwallet nor its pages."""

import copy
import importlib.util
import json
import threading
from base64 import b64decode
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import pytest

ROOT = Path(__file__).parents[2]
VECTORS = json.loads((ROOT / "test/ledger_log/vectors.json").read_text())
RECEIPT = VECTORS["receipt"]

spec = importlib.util.spec_from_file_location("check_receipt", ROOT / "web/public/check-receipt.py")
script = importlib.util.module_from_spec(spec)
spec.loader.exec_module(script)


def run(tmp_path, receipt, *arguments):
    file = tmp_path / "receipt.json"
    file.write_text(json.dumps(receipt))
    return script.main([str(file), *arguments])


def test_a_good_receipt(tmp_path, capsys):
    assert run(tmp_path, RECEIPT) == 0
    said = capsys.readouterr().out
    assert "entry 301" in said and "-5,000 USD" in said and "hidden" in said and "4,805" not in said


@pytest.mark.parametrize("old, new", [("-5000", "-500"), ("1798000000", "1798000001"), ("700", "701")])
def test_a_changed_receipt(tmp_path, capsys, old, new):
    text = json.dumps(RECEIPT).replace(f"\\n{old}", f"\\n{new}", 1)
    assert text != json.dumps(RECEIPT)
    assert run(tmp_path, json.loads(text)) == 1
    assert "NOT GOOD" in capsys.readouterr().out


def test_a_receipt_with_a_line_left_out(tmp_path):
    receipt = copy.deepcopy(RECEIPT)
    receipt["entries"][0]["parts"].pop()
    assert run(tmp_path, receipt) == 1


def test_growth_between_every_two_sizes():
    roots = {int(size): b64decode(root) for size, root in VECTORS["tree"]["roots"].items()}
    for proof in VECTORS["tree"]["consistency"]:
        earlier, size, path = proof["earlier"], proof["size"], [b64decode(one) for one in proof["path"]]
        assert script.only_grew(earlier, roots[earlier], size, roots[size], path)
        assert not script.only_grew(earlier, bytes(32), size, roots[size], path)
        assert not script.only_grew(earlier, roots[earlier], size, bytes(32), path)


@pytest.fixture
def site():
    """A jwallet that shows the record of the example receipt; tests change what it says."""
    record = {"checkpoint": RECEIPT["checkpoint"], "public_key": RECEIPT["public_key"], "ended": []}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            url = urlparse(self.path)
            query = parse_qs(url.query)
            answer = record
            if url.path == "/books/proof":
                wanted = int(query["earlier"][0]), int(query["size"][0])
                proofs = VECTORS["tree"]["consistency"]
                answer = {"path": next(p["path"] for p in proofs if (p["earlier"], p["size"]) == wanted)}
            self.send_response(200)
            self.end_headers()
            self.wfile.write(json.dumps(answer).encode())

        def log_message(self, *_):
            pass

    server = HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{server.server_port}", record
    server.shutdown()


def seen(size, monkeypatch):
    """What was remembered when the record had this many entries. Its signature is not what is tested here."""
    monkeypatch.setattr(script, "signed_by", lambda *_: True)
    text = f"jwallet/books/0a1b2c3d\n{size}\n{VECTORS['tree']['roots'][str(size)]}\n\nx AAAAAAAA\n"
    return {"origin": "jwallet/books/0a1b2c3d", "size": size, "checkpoint": text, "public_key": RECEIPT["public_key"]}


def test_watching_remembers_and_compares(site, tmp_path, monkeypatch, capsys):
    monkeypatch.chdir(tmp_path)
    assert script.main([site[0]]) == 0
    assert json.loads((tmp_path / script.SEEN).read_text())["size"] == 700
    (tmp_path / script.SEEN).write_text(json.dumps(seen(257, monkeypatch)))
    assert script.main([site[0]]) == 0
    assert "from 257 to 700" in capsys.readouterr().out


def test_a_rewritten_past_is_seen_and_not_forgotten(site, tmp_path, monkeypatch, capsys):
    monkeypatch.chdir(tmp_path)
    old = seen(257, monkeypatch)
    old["checkpoint"] = old["checkpoint"].replace(VECTORS["tree"]["roots"]["257"], VECTORS["tree"]["roots"]["256"])
    (tmp_path / script.SEEN).write_text(json.dumps(old))
    for _ in range(2):
        assert script.main([site[0]]) == 1
        assert "past was changed" in capsys.readouterr().out


def test_a_new_record_says_why(site, tmp_path, monkeypatch, capsys):
    monkeypatch.chdir(tmp_path)
    old = seen(257, monkeypatch) | {"origin": "jwallet/books/older"}
    site[1]["ended"] = [{"origin": "jwallet/books/older", "reason": "A disk failed."}]
    (tmp_path / script.SEEN).write_text(json.dumps(old))
    assert script.main([site[0]]) == 1
    assert "A disk failed." in capsys.readouterr().out


def test_a_receipt_and_the_site(site, tmp_path, capsys):
    assert run(tmp_path, RECEIPT, site[0]) == 0
    assert "Only grew" in capsys.readouterr().out
