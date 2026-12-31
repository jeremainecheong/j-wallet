"""What travels through Kafka fits the shape everybody else is told about (docs/architecture/0026)."""

import json
import re
import subprocess
import sys
from pathlib import Path

from world import everything

from fraud_watch.checks import parse
from fraud_watch.job import as_json
from fraud_watch.patterns import run

ROOT = Path(__file__).resolve().parents[3]
EVENTS = ROOT / "ruby/gems/jwallet-shared/events"
CHECK = json.loads((EVENTS / "jwallet.risk-checks.v1/risk.assessed.v1.json").read_text())
FOUND = json.loads((EVENTS / "jwallet.risk-findings.v1/risk.found.v1.json").read_text())
TYPES = {"string": str, "integer": int, "object": dict, "array": list}

A, B, C, D = (f"{i:08d}-0000-4000-8000-000000000000" for i in range(4))


def transfer(number: int, sender: str, recipient: str) -> dict:
    """With every field the shape promises, and nothing else."""
    row = dict.fromkeys(CHECK["required"]) | {
        "id": f"{number:08d}-0000-4000-9000-000000000000",
        "event_type": "risk.assessed",
        "schema_version": 1,
        "operation": "transfer",
        "action": "ALLOW",
        "enforced": True,
        "amount": 20_000,
        "currency": "USD",
        "buyer_id": sender,
        "counterparty_id": recipient,
        "signals": {"amount": 20_000, "new_recipient": True},
        "created_at": f"2027-01-01T10:{number:02d}:00Z",
    }
    assert set(row) == set(CHECK["properties"])
    return row


CHAIN = [transfer(1, A, B), transfer(2, B, C), transfer(3, C, D)]


def fits(schema: dict, value) -> bool:
    if type(value) is not TYPES[schema["type"]]:
        return False
    if "const" in schema and value != schema["const"] or value not in schema.get("x-values", [value]):
        return False
    if isinstance(value, dict):
        return set(schema["required"]) <= set(value) and all(
            name in schema["properties"] and fits(schema["properties"][name], field) for name, field in value.items()
        )
    return all(fits(schema["items"], item) for item in value) if isinstance(value, list) else True


def test_the_changefeed_sends_the_promised_fields():
    query = (ROOT / "db/changefeeds/risk-checks.sql").read_text().split("AS SELECT")[1].split("FROM")[0]
    fields = [re.split(r"\s+AS\s+", field.strip())[-1] for field in query.split(",")]
    assert sorted(fields) == sorted(CHECK["required"]) == sorted(CHECK["properties"])


def test_findings_have_the_promised_shape():
    findings = [json.loads(as_json(finding)) for finding in run(map(parse, everything(1).messages()))]
    assert {finding["pattern"] for finding in findings} == set(FOUND["properties"]["pattern"]["x-values"])
    assert {finding["kind"] for finding in findings} == set(FOUND["properties"]["kind"]["x-values"])
    assert all(fits(FOUND, finding) for finding in findings)


def test_the_replay_answers_every_line_with_a_line():
    lines = "".join(json.dumps(row) + "\n" for row in CHAIN)
    answer = subprocess.run([sys.executable, "-m", "fraud_watch.replay"], input=lines, capture_output=True, text=True, check=True)
    found = [json.loads(line) for line in answer.stdout.splitlines()]
    assert [bool(findings) for findings in found] == [False, False, True]
    assert {finding["value"] for finding in found[-1]} == {B, C, D}
