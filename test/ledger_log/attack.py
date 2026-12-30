"""Changes the past in every way we could think of and shows who notices. Run by attack.sh, on a database of its own.

Three readers look after each attack:

  double entry   does every journal still add up to zero? What books without a sealed log have.
  nightly audit  jwallet_recon.ledger_log, exactly as it runs every night.
  a customer     web/public/check-receipt.py, holding the record as it was before the attack: it opens the receipt of
                 the payment again, and compares today's record with the one it remembers.
"""

import contextlib
import importlib.util
import io
import json
import os
import shlex
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

import psycopg
from jwallet_common import db
from jwallet_recon import ledger_log

HERE = Path(__file__).parent
spec = importlib.util.spec_from_file_location("check_receipt", HERE.parents[1] / "web/public/check-receipt.py")
phone = importlib.util.module_from_spec(spec)
spec.loader.exec_module(phone)

# In the order they can be emptied. Filled again the other way round.
TABLES = ("ledger_log.entries", "ledger_log.nodes", "ledger_log.checkpoints", "ledger.postings", "ledger.journals")


ITS_LINES = "WHERE journal_id = %(journal)s"


@dataclass(frozen=True)
class Attack:
    name: str
    sql: tuple[str, ...] = ()
    forge: bool = False
    # Who has to notice. Anything else fails the drill, an alarm that should not be there as well.
    noticed_by: frozenset[str] = field(default_factory=lambda: frozenset({"audit", "customer"}))


ATTACKS = (
    Attack("Nothing at all", noticed_by=frozenset()),
    Attack(
        "Add a cent, on one side only",
        (f"UPDATE ledger.postings SET amount = amount + 1 {ITS_LINES} AND amount > 0",),
        noticed_by=frozenset({"double entry", "audit", "customer"}),
    ),
    Attack("Double an amount, on both sides", (f"UPDATE ledger.postings SET amount = amount * 2 {ITS_LINES}",)),
    Attack(
        "Move a payment back by one second",
        ("UPDATE ledger.journals SET created_at = created_at - INTERVAL '1 second' WHERE id = %(journal)s",),
    ),
    Attack(
        "Send the money to another account",
        (
            f"""UPDATE ledger.postings SET ledger_account_id =
              (SELECT id FROM ledger.ledger_accounts
                WHERE id NOT IN (SELECT ledger_account_id FROM ledger.postings {ITS_LINES}) LIMIT 1)
            {ITS_LINES} AND amount > 0""",
        ),
    ),
    Attack(
        "Delete a payment",
        (f"DELETE FROM ledger.postings {ITS_LINES}", "DELETE FROM ledger.journals WHERE id = %(journal)s"),
    ),
    Attack(
        "Slip in a payment nobody made, a day ago",
        (
            """INSERT INTO ledger.journals (id, kind, reference_type, reference_id, created_at)
           SELECT %(new)s, kind, reference_type, gen_random_uuid(), created_at FROM ledger.journals
            WHERE id = %(journal)s""",
            f"""INSERT INTO ledger.postings (id, journal_id, ledger_account_id, amount, currency)
            SELECT gen_random_uuid(), %(new)s, ledger_account_id, amount, currency FROM ledger.postings {ITS_LINES}""",
        ),
        noticed_by=frozenset({"audit"}),
    ),
    Attack(
        "Change an amount and its seal",
        (
            f"UPDATE ledger.postings SET amount = amount * 2 {ITS_LINES}",
            "UPDATE ledger_log.entries SET leaf = %(leaf)s WHERE journal_id = %(journal)s",
        ),
    ),
    Attack(
        "Cut a payment out of the record too",
        (
            f"DELETE FROM ledger.postings {ITS_LINES}",
            "DELETE FROM ledger.journals WHERE id = %(journal)s",
            "DELETE FROM ledger_log.entries WHERE journal_id = %(journal)s",
        ),
    ),
    Attack(
        "Write a new seal without the signing key",
        (
            """UPDATE ledger_log.checkpoints
              SET root = %(leaf)s,
                  note = regexp_replace(note, E'\\n[^\\n]*\\n\\n', E'\\n' || encode(%(leaf)s, 'base64') || E'\\n\\n')
            WHERE size = %(size)s""",
        ),
    ),
    Attack("Rewrite everything and sign it with the stolen key", forge=True, noticed_by=frozenset({"customer"})),
)


def ruby(*arguments: str) -> str:
    command = [*shlex.split(os.environ["RUBY"]), os.environ["BOOKS"], *arguments]
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout  # noqa: S603


def look(journal: str, seen: dict | None) -> tuple[dict | None, str | None]:
    """What the customer's own program makes of the site: (what it remembers now, what is wrong)."""
    asked = json.dumps({"journal": journal, "size": seen and seen["size"]})
    with contextlib.redirect_stdout(io.StringIO()):
        try:
            site = json.loads(ruby("look", asked))
            if site["receipt"] is None:
                raise phone.Wrong("the payment has no receipt any more")
            held = phone.check_receipt(site["receipt"])
            phone.get = lambda _site, path, **_: site["record"] if path == "/books/record" else {"path": site["path"]}
            phone.check_growth("", seen)
            return held, None
        except phone.Wrong as wrong:
            return None, str(wrong)
        except subprocess.CalledProcessError:
            return None, "the site cannot make a proof any more"


def unbalanced(admin) -> int:
    sums = "SELECT 1 FROM ledger.postings GROUP BY journal_id HAVING sum(amount) <> 0"
    return admin.execute(f"SELECT count(*) FROM ({sums})").fetchone()[0]


def main() -> int:
    admin = psycopg.connect(os.environ["ADMIN_DATABASE_URL"], autocommit=True)
    pool = db.pool(os.environ["RECON_DATABASE_URL"], max_size=8)
    admin.execute("CREATE SCHEMA drill")
    for table in TABLES:
        admin.execute(f"CREATE TABLE drill.{table.replace('.', '_')} AS SELECT * FROM {table}")
    size = admin.execute("SELECT max(size) FROM ledger_log.checkpoints").fetchone()[0]
    chosen = "SELECT journal_id::STRING FROM ledger_log.entries WHERE idx = %s"
    journal = admin.execute(chosen, (size // 3,)).fetchone()[0]
    values = {"journal": journal, "size": size, "leaf": os.urandom(32), "new": "00000000-0000-4000-8000-000000000001"}
    seen, wrong = look(journal, None)
    if wrong:
        raise SystemExit(f"the customer's first look failed: {wrong}")

    rows, surprises = [], 0
    for attack in ATTACKS:
        with admin.transaction():
            for statement in attack.sql:
                admin.execute(statement, values)
        if attack.forge:
            ruby("forge", journal)
        started = time.perf_counter()
        check = ledger_log.Check(pool)
        findings = check.run()
        took = time.perf_counter() - started
        _, wrong = look(journal, seen)
        noticed = {
            "double entry": unbalanced(admin) and "yes",
            "audit": findings and ", ".join(sorted({finding.check for finding in findings})),
            "customer": wrong,
        }
        surprise = {who for who, what in noticed.items() if what} != attack.noticed_by
        surprises += surprise
        name = attack.name + (" (NOT AS EXPECTED)" if surprise else "")
        rows.append((name, *(what or "no" for what in noticed.values())))
        print(f"{'!!' if surprise else 'ok'}  {attack.name} (audit {took * 1000:.0f} ms)", file=sys.stderr)
        for table in TABLES:
            admin.execute(f"DELETE FROM {table} WHERE true")
        for table in reversed(TABLES):
            admin.execute(f"INSERT INTO {table} SELECT * FROM drill.{table.replace('.', '_')}")

    print(f"\n{size:,} sealed journals; the attacks go for number {size // 3 + 1:,}.\n")
    print("| With full access to the database | Double entry | The nightly audit | A customer who looked before |")
    print("| --- | --- | --- | --- |")
    for row in rows:
        print("| " + " | ".join(row) + " |")
    return 1 if surprises else 0


if __name__ == "__main__":
    sys.exit(main())
