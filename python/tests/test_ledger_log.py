"""The check of the sealed log: the formats it shares with core, and what it says when the books were tampered with."""

import json
import os
import uuid
from base64 import b64decode
from pathlib import Path

import psycopg
import pytest
from jwallet_common import db
from jwallet_recon import ledger_log, p256

VECTORS = json.loads((Path(__file__).parents[2] / "test/ledger_log/vectors.json").read_text())


def leaves() -> list[bytes]:
    sealed = b64decode(VECTORS["entry"]["leaf"])
    return [sealed if number == 300 else ledger_log.leaf(f"entry {number}".encode()) for number in range(700)]


def test_an_entry_hashes_as_core_hashed_it():
    entry = VECTORS["entry"]
    assert [part.decode() for part in ledger_log.parts(entry["journal"], entry["postings"])] == [
        part["text"] for part in entry["parts"]
    ]
    assert ledger_log.entry_leaf(entry["journal"], entry["postings"], b64decode(entry["salt"])) == b64decode(
        entry["leaf"]
    )


def test_the_tree_has_cores_root_at_every_size():
    tree = ledger_log.Tree()
    roots = {}
    for value in leaves():
        tree.add(value)
        roots[str(tree.size)] = tree.root()
    for size, root in VECTORS["tree"]["roots"].items():
        assert roots[size] == b64decode(root)


def test_only_the_signed_text_is_accepted():
    note, key = VECTORS["receipt"]["checkpoint"], b64decode(VECTORS["receipt"]["public_key"])
    body, signature = note.split("\n\n")
    signature = b64decode(signature.split()[-1])[4:]
    message = f"{body}\n".encode()
    assert p256.verify(key, signature, message)
    assert not p256.verify(key, signature, message.replace(b"700", b"701"))
    assert not p256.verify(key, signature[:-1] + bytes([signature[-1] ^ 1]), message)
    assert not p256.verify(key[:-1] + bytes([key[-1] ^ 1]), signature, message)
    assert not p256.verify(key, b"", message)


@pytest.mark.skipif(
    not (os.environ.get("RECON_DATABASE_URL") and os.environ.get("ADMIN_DATABASE_URL")),
    reason="needs a running CockroachDB",
)
class TestTampering:
    """A small log written here, by the test, in the database's own tables. Every way to rewrite it is then tried."""

    SIZE = 600

    @pytest.fixture
    def admin(self):
        with psycopg.connect(os.environ["ADMIN_DATABASE_URL"], autocommit=True) as conn:
            yield conn

    @pytest.fixture
    def log(self, admin, monkeypatch):
        # This test has no signing key, so what it signs is accepted by a rule of its own.
        monkeypatch.setattr(
            ledger_log.p256, "verify", lambda key, signature, message: signature == b"sig" and key == b"key"
        )
        # Finished before it began: core's own specs share this database.
        number = admin.execute("SELECT COALESCE(max(id), 0) + 1 FROM ledger_log.logs").fetchone()[0]
        origin = f"jwallet/books/test-{uuid.uuid4().hex[:8]}"
        admin.execute(
            "INSERT INTO ledger_log.logs (id, origin, public_key, reason) VALUES (%s, %s, 'key', 'A test.')",
            (number, origin),
        )
        admin.execute("INSERT INTO ledger_log.progress (log_id, cursor, cursor_at) VALUES (%s, 1, now())", (number,))
        journals = self.journals(admin)
        self.seal(admin, number, origin, journals)
        yield number, journals
        admin.execute("DELETE FROM ledger.postings WHERE journal_id = ANY(%s)", (journals,))
        admin.execute("DELETE FROM ledger.journals WHERE id = ANY(%s)", (journals,))
        for table in ("progress", "checkpoints", "nodes", "entries"):
            admin.execute(f"DELETE FROM ledger_log.{table} WHERE log_id = %s", (number,))
        admin.execute("DELETE FROM ledger_log.logs WHERE id = %s", (number,))

    def journals(self, admin) -> list[uuid.UUID]:
        ids = [uuid.uuid4() for _ in range(self.SIZE)]
        account = admin.execute("SELECT id FROM ledger.ledger_accounts WHERE purpose = 'fee_revenue'").fetchone()[0]
        with admin.cursor() as cur:
            cur.execute(
                "INSERT INTO ledger.journals (id, kind, reference_type, reference_id) "
                "SELECT id, 'log_test', 'test', gen_random_uuid() FROM unnest(%s::UUID[]) AS t (id)",
                (ids,),
            )
            for amount in (-700, 700):
                cur.execute(
                    "INSERT INTO ledger.postings (journal_id, ledger_account_id, amount, currency) "
                    "SELECT id, %s, %s, 'USD' FROM unnest(%s::UUID[]) AS t (id)",
                    (account, amount, ids),
                )
        return ids

    def seal(self, admin, number, origin, journals):
        tree, salt = ledger_log.Tree(), b"s" * 32
        with admin.cursor() as cur:
            cur.executemany(
                "INSERT INTO ledger_log.entries (log_id, idx, journal_id, salt, leaf) VALUES (%s, %s, %s, %s, %s)",
                [(number, index, journal, salt, b"?" * 32) for index, journal in enumerate(journals)],
            )
        with (
            db.pool(max_size=2) as pool,
            pool.connection() as conn,
            conn.cursor(row_factory=ledger_log.dict_row) as cur,
        ):
            span = {"log": number, "first": 0, "end": self.SIZE}
            rows = cur.execute(ledger_log.ENTRIES_SQL, span).fetchall()
            postings = cur.execute(ledger_log.POSTINGS_SQL, span).fetchall()
        nodes, updates = [], []
        for row in rows:
            value = ledger_log.entry_leaf(row, [p for p in postings if p["idx"] == row["idx"]], salt)
            updates.append((value, number, row["idx"]))
            nodes += [(number, *node) for node in tree.add(value)]
            if tree.size in (100, 300, self.SIZE):
                self.checkpoint(admin, number, origin, tree)
        with admin.cursor() as cur:
            cur.executemany("UPDATE ledger_log.entries SET leaf = %s WHERE log_id = %s AND idx = %s", updates)
            cur.executemany("INSERT INTO ledger_log.nodes (log_id, level, idx, hash) VALUES (%s, %s, %s, %s)", nodes)

    def checkpoint(self, admin, number, origin, tree):
        note = f"{origin}\n{tree.size}\n{ledger_log.b64encode(tree.root()).decode()}\n\n- x AAAAAHNpZw==\n"
        admin.execute(
            "INSERT INTO ledger_log.checkpoints (log_id, size, root, note) VALUES (%s, %s, %s, %s)",
            (number, tree.size, tree.root(), note),
        )

    def found(self) -> set[str]:
        with db.pool() as pool:
            return {finding.check for finding in ledger_log.Check(pool).run()}

    def test_books_nobody_touched_are_fine(self, log):
        assert self.found() == set()

    @pytest.mark.parametrize(
        "sql",
        [
            "UPDATE ledger.postings SET amount = amount + 1 WHERE journal_id = %s AND amount > 0",
            "UPDATE ledger.journals SET created_at = created_at - INTERVAL '1 microsecond' WHERE id = %s",
            "UPDATE ledger.journals SET kind = 'refund' WHERE id = %s",
            "DELETE FROM ledger.postings WHERE journal_id = %s AND amount > 0",
        ],
    )
    def test_a_changed_journal_shows(self, admin, log, sql):
        admin.execute(sql, (log[1][42],))
        assert self.found() == {"journal_changed"}

    def test_a_deleted_journal_shows(self, admin, log):
        admin.execute("DELETE FROM ledger.postings WHERE journal_id = %s", (log[1][42],))
        admin.execute("DELETE FROM ledger.journals WHERE id = %s", (log[1][42],))
        assert self.found() == {"journal_deleted"}

    def test_changing_the_entry_to_match_breaks_the_hashes_above_it(self, admin, log):
        admin.execute("UPDATE ledger_log.entries SET leaf = %s WHERE log_id = %s AND idx = 42", (b"!" * 32, log[0]))
        assert self.found() == {"journal_changed", "hash_changed", "checkpoint_broken"}

    def test_two_entries_that_changed_places_show(self, admin, log):
        a, b = log[1][10], log[1][20]
        swap = "UPDATE ledger_log.entries SET journal_id = %s WHERE log_id = %s AND idx = %s"
        for journal, index in ((uuid.uuid4(), 10), (a, 20), (b, 10)):
            admin.execute(swap, (journal, log[0], index))
        assert self.found() == {"journal_changed"}

    def test_a_missing_entry_shows(self, admin, log):
        admin.execute("DELETE FROM ledger_log.entries WHERE log_id = %s AND idx = 42", (log[0],))
        assert self.found() == {"entries_missing"}

    def test_a_checkpoint_made_up_without_the_key_shows(self, admin, log):
        root = b"!" * 32
        note = f"x\n100\n{ledger_log.b64encode(root).decode()}\n\n- x AAAAAHNpZw==\n"
        admin.execute(
            "UPDATE ledger_log.checkpoints SET root = %s, note = %s WHERE log_id = %s AND size = 100",
            (root, note, log[0]),
        )
        assert self.found() == {"checkpoint_broken", "signature_wrong"}

    def test_a_journal_that_was_never_sealed_shows(self, admin, log):
        admin.execute(
            "UPDATE ledger_log.progress SET walked_at = now(), cursor_at = now() WHERE log_id = %s", (log[0],)
        )
        extra = admin.execute(
            "INSERT INTO ledger.journals (kind, reference_type, reference_id, created_at) "
            "VALUES ('log_test', 'test', gen_random_uuid(), now() - INTERVAL '1 hour') RETURNING id"
        ).fetchone()[0]
        log[1].append(extra)
        assert "journal_not_sealed" in self.found()
