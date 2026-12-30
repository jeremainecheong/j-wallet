"""Is the ledger still what was sealed into its log?

Core (Ruby) writes the log, seconds after each journal: packs/ledger_log. This
reads the books as they are now and works everything out again, in code that
shares nothing with core's: every journal's text and hash, every hash above
it, and the root of every checkpoint that was ever signed. One changed cent,
date or account anywhere in the past changes a hash.

What it cannot see is a history rewritten as a whole and signed again by
someone who has the database and the signing key. That shows to whoever kept
an older checkpoint: customers' devices and the public log (Publisher).

The formats are held to core's by test/ledger_log/vectors.json.
"""

import hmac
import json
import random
from base64 import b64decode, b64encode
from collections import Counter
from collections.abc import Iterable, Iterator
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from hashlib import sha256
from itertools import batched, groupby

from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from . import p256

WIDTH = 256
CHUNK = 16 * WIDTH
# More than this of one kind says nothing new.
MOST_FINDINGS = 100
# Checking a signature takes milliseconds, so of a long log only these are checked: a change deep in the past
# breaks every checkpoint after it, and a recent one breaks the newest.
NEWEST_SIGNATURES = 100
RANDOM_SIGNATURES = 400


def commitment(salt: bytes, text: bytes) -> bytes:
    return sha256(salt + text).digest()


def leaf(data: bytes) -> bytes:
    return sha256(b"\x00" + data).digest()


def parent(left: bytes, right: bytes) -> bytes:
    return sha256(b"\x01" + left + right).digest()


def text(kind: str, *fields: object) -> bytes:
    return "".join(f"{'-' if value is None else value}\n" for value in (kind, *fields)).encode()


def parts(journal: dict, postings: list[dict]) -> list[bytes]:
    """The journal as the log writes it down: itself, then its postings by id."""
    header = ("id", "kind", "reference_type", "reference_id", "reverses_journal_id", "created_at_micros")
    line = ("id", "ledger_account_id", "owner_type", "owner_id", "purpose", "amount", "currency")
    return [text("jwallet-journal-v1", *(journal[name] for name in header))] + [
        text("jwallet-posting-v1", *(row[name] for name in line)) for row in sorted(postings, key=lambda row: row["id"])
    ]


def entry_leaf(journal: dict, postings: list[dict], salt: bytes) -> bytes:
    return leaf(
        b"".join(
            commitment(hmac.digest(salt, f"part {number}".encode(), "sha256"), part)
            for number, part in enumerate(parts(journal, postings))
        )
    )


@dataclass
class Tree:
    """The hash tree, entry by entry, keeping only the hashes on its right edge."""

    size: int = 0
    edge: list[tuple[int, bytes]] = field(default_factory=list)

    def add(self, entry: bytes) -> list[tuple[int, int, bytes]]:
        """Returns the full subtrees of 256, 65,536, ... entries that this completes, as (level, index, hash)."""
        done = []
        height, value = 0, entry
        while self.edge and self.edge[-1][0] == height:
            value = parent(self.edge.pop()[1], value)
            height += 1
            if height % 8 == 0:
                done.append((height // 8, self.size >> height, value))
        self.edge.append((height, value))
        self.size += 1
        return done

    def root(self) -> bytes:
        *others, (_, value) = self.edge
        for _, left in reversed(others):
            value = parent(left, value)
        return value


ENTRIES_SQL = """
SELECT e.idx, e.leaf, e.salt, e.journal_id::STRING AS id, j.id IS NOT NULL AS found, j.kind, j.reference_type,
       j.reference_id::STRING AS reference_id, j.reverses_journal_id::STRING AS reverses_journal_id,
       (extract(epoch FROM j.created_at) * 1000000)::DECIMAL::INT8 AS created_at_micros
  FROM ledger_log.entries AS e
  LEFT LOOKUP JOIN ledger.journals AS j ON j.id = e.journal_id
 WHERE e.log_id = %(log)s AND e.idx >= %(first)s AND e.idx < %(end)s
 ORDER BY e.idx
"""
POSTINGS_SQL = """
SELECT e.idx, p.id::STRING AS id, p.ledger_account_id::STRING AS ledger_account_id, a.owner_type,
       a.owner_id::STRING AS owner_id, a.purpose, p.amount, p.currency
  FROM ledger_log.entries AS e
 INNER LOOKUP JOIN ledger.postings@postings_of_journal AS p ON p.journal_id = e.journal_id
  LEFT LOOKUP JOIN ledger.ledger_accounts AS a ON a.id = p.ledger_account_id
 WHERE e.log_id = %(log)s AND e.idx >= %(first)s AND e.idx < %(end)s
 ORDER BY e.idx
"""
# What the sealing process says it has seen, less ten minutes for clocks that differ and payments that took long.
UNSEALED_SQL = """
SELECT j.id::STRING FROM ledger.journals AS j
 WHERE j.id BETWEEN %(first)s AND %(last)s AND j.created_at < %(seen)s::TIMESTAMPTZ - INTERVAL '10 minutes'
   AND NOT EXISTS (SELECT 1 FROM ledger_log.entries AS e WHERE e.journal_id = j.id AND e.log_id = %(log)s)
 LIMIT %(most)s
"""
SAVE_SQL = """
INSERT INTO recon.exceptions (run_id, kind, source, reference, detail, last_seen_run_id, last_seen_at)
VALUES (%(run)s, 'drift', 'ledger_log', %(reference)s, %(detail)s::JSONB, %(run)s, now())
ON CONFLICT (source, reference) WHERE resolved_at IS NULL
DO UPDATE SET detail = excluded.detail, last_seen_run_id = excluded.last_seen_run_id, last_seen_at = now()
"""


@dataclass(frozen=True)
class Finding:
    check: str
    reference: str
    detail: dict


def _read_chunk(pool: ConnectionPool, log: int, first: int, end: int) -> tuple[list[tuple[int, bytes]], list[Finding]]:
    """[(index, leaf as stored)] of a stretch of the log, and what no longer fits the ledger."""
    span = {"log": log, "first": first, "end": end}
    with pool.connection() as conn, conn.cursor(row_factory=dict_row) as cur:
        entries = cur.execute(ENTRIES_SQL, span).fetchall()
        postings = cur.execute(POSTINGS_SQL, span).fetchall()
    of_entry = {idx: list(rows) for idx, rows in groupby(postings, key=lambda row: row["idx"])}
    findings = []
    for entry in entries:
        if not entry["found"]:
            detail = {"entry": entry["idx"], "says": "This journal was sealed and is gone from the ledger."}
            findings.append(Finding("journal_deleted", f"journal:{entry['id']}", detail))
        elif entry_leaf(entry, of_entry.get(entry["idx"], []), entry["salt"]) != entry["leaf"]:
            detail = {"entry": entry["idx"], "says": "This journal or its postings are not what was sealed."}
            findings.append(Finding("journal_changed", f"journal:{entry['id']}", detail))
    return [(entry["idx"], entry["leaf"]) for entry in entries], findings


def _signed(note: str, public_key: bytes, log: dict, size: int, root: bytes) -> bool:
    """Is this the text that belongs to the checkpoint, and is it signed with the log's key?"""
    body, _, signatures = note.partition("\n\n")
    if body != f"{log['origin']}\n{size}\n{b64encode(root).decode()}":
        return False
    try:
        signature = b64decode(signatures.split()[-1], validate=True)
    except IndexError, ValueError:
        return False
    return p256.verify(public_key, signature[4:], f"{body}\n".encode())


class Check:
    def __init__(self, pool: ConnectionPool, threads: int = 8):
        self.pool = pool
        self.threads = threads
        self.counts: Counter[str] = Counter()
        self.findings: list[Finding] = []
        self.size = 0

    def run(self) -> list[Finding]:
        with self.pool.connection() as conn, conn.cursor(row_factory=dict_row) as cur:
            log = cur.execute(
                """SELECT l.id, l.origin, l.public_key, p.cursor_at, p.walked_at, p.walked_to,
                          (SELECT max(size) FROM ledger_log.checkpoints AS c WHERE c.log_id = l.id) AS size
                     FROM ledger_log.logs AS l JOIN ledger_log.progress AS p ON p.log_id = l.id
                    ORDER BY l.id DESC LIMIT 1"""
            ).fetchone()
        if log is None or log["size"] is None:
            return []
        self.size = log["size"]
        with ThreadPoolExecutor(max_workers=self.threads, thread_name_prefix="ledger-log") as threads:
            self._tree(threads, log)
            self._signatures(threads, log)
            if log["walked_at"] and not log["walked_to"]:  # in the middle of a walk some are still to come
                self._unsealed(threads, log)
        return self.findings

    def _found(self, findings: Iterable[Finding]) -> None:
        for finding in findings:
            self.counts[finding.check] += 1
            if self.counts[finding.check] <= MOST_FINDINGS:
                self.findings.append(finding)

    def _tree(self, threads: ThreadPoolExecutor, log: dict) -> None:
        tree = Tree()
        starts = range(0, self.size, CHUNK)
        # A few stretches at a time, so a long log is never in memory as a whole.
        for some in batched(starts, 2 * self.threads, strict=False):
            ends = [min(first + CHUNK, self.size) for first in some]
            chunks = threads.map(lambda first, end: _read_chunk(self.pool, log["id"], first, end), some, ends)
            for first, end, (leaves, findings) in zip(some, ends, chunks, strict=True):
                self._found(findings)
                if [index for index, _ in leaves] != list(range(first, end)):
                    detail = {
                        "from": first,
                        "to": end,
                        "says": "Entries are missing from the log, so nothing after them adds up.",
                    }
                    self._found([Finding("entries_missing", f"log:{log['id']}:entries", detail)])
                    return
                self._stretch(log, tree, first, end, [value for _, value in leaves])

    def _stretch(self, log: dict, tree: Tree, first: int, end: int, leaves: list[bytes]) -> None:
        nodes, roots = self._stored(log, first, end)
        for value in leaves:
            for level, index, hashed in tree.add(value):
                if nodes.get((level, index)) != hashed:
                    detail = {
                        "level": level,
                        "index": index,
                        "says": "A stored hash is not the hash of what is below it.",
                    }
                    self._found([Finding("hash_changed", f"log:{log['id']}:node:{level}:{index}", detail)])
            if (root := roots.get(tree.size)) and root != tree.root():
                detail = {"size": tree.size, "says": "The log no longer adds up to what was signed at this size."}
                self._found([Finding("checkpoint_broken", f"log:{log['id']}:checkpoint:{tree.size}", detail)])

    def _stored(self, log: dict, first: int, end: int) -> tuple[dict[tuple[int, int], bytes], dict[int, bytes]]:
        """The hashes above these entries that they complete, and the roots signed among them."""
        nodes = {}
        with self.pool.connection() as conn:
            for level in range(1, 8):
                span = (log["id"], level, first >> (8 * level), end >> (8 * level))
                if span[2] == span[3]:
                    break
                rows = conn.execute(
                    "SELECT idx, hash FROM ledger_log.nodes "
                    "WHERE log_id = %s AND level = %s AND idx >= %s AND idx < %s",
                    span,
                )
                nodes |= {(level, index): value for index, value in rows}
            roots = conn.execute(
                "SELECT size, root FROM ledger_log.checkpoints WHERE log_id = %s AND size > %s AND size <= %s",
                (log["id"], first, end),
            )
            return nodes, dict(roots.fetchall())

    def _signatures(self, threads: ThreadPoolExecutor, log: dict) -> None:
        with self.pool.connection() as conn:
            chosen = list(self._chosen(conn, log))
        good = threads.map(lambda row: _signed(row[2], log["public_key"], log, row[0], row[1]), chosen)
        for (size, _, _), valid in zip(chosen, good, strict=True):
            if not valid:
                detail = {"size": size, "says": "Nobody with the log's key signed this checkpoint."}
                self._found([Finding("signature_wrong", f"log:{log['id']}:signature:{size}", detail)])

    def _chosen(self, conn, log: dict) -> Iterator[tuple[int, bytes, str]]:
        """(size, root, note) of the newest checkpoints, the published ones and some at random."""
        columns = "SELECT c.size, c.root, c.note FROM ledger_log.checkpoints AS c"
        which = {"log": log["id"], "size": self.size, "newest": NEWEST_SIGNATURES}
        seen = conn.execute(
            f"{columns} WHERE log_id = %(log)s AND size <= %(size)s ORDER BY size DESC LIMIT %(newest)s", which
        ).fetchall()
        seen += conn.execute(
            f"{columns} JOIN ledger_log.publications USING (log_id, size) WHERE log_id = %(log)s", which
        )
        for _ in range(RANDOM_SIGNATURES if len(seen) >= NEWEST_SIGNATURES else 0):
            near = which | {"near": random.randrange(1, self.size + 1)}  # noqa: S311
            seen += conn.execute(f"{columns} WHERE log_id = %(log)s AND size >= %(near)s ORDER BY size LIMIT 1", near)
        yield from {row[0]: row for row in seen}.values()

    def _unsealed(self, threads: ThreadPoolExecutor, log: dict) -> None:
        def missing(digit: int) -> list[str]:
            span = {
                "first": f"{digit:x}{'0' * 31}",
                "last": f"{digit:x}{'f' * 31}",
                "log": log["id"],
                "most": MOST_FINDINGS,
                "seen": log["cursor_at"],
            }
            with self.pool.connection() as conn:
                return [row[0] for row in conn.execute(UNSEALED_SQL, span)]

        for ids in threads.map(missing, range(16)):
            says = {"says": "This journal is older than ten minutes and not in the log."}
            self._found(Finding("journal_not_sealed", f"journal:{journal}", says) for journal in ids)


def run(pool: ConnectionPool, run_id: str, threads: int = 8) -> int:
    """One recon run: every difference becomes a recon.exceptions row. Returns how many there are."""
    check = Check(pool, threads)
    findings = check.run()
    with pool.connection() as conn, conn.transaction():
        for finding in findings:
            detail = {"check": finding.check, "of_this_kind": check.counts[finding.check]} | finding.detail
            conn.execute(SAVE_SQL, {"run": run_id, "reference": finding.reference, "detail": json.dumps(detail)})
        conn.execute(
            "UPDATE recon.runs SET stats = %s::JSONB WHERE id = %s",
            (json.dumps({"entries": check.size, "findings": dict(check.counts)}), run_id),
        )
    return check.counts.total()
