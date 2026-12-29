#!/usr/bin/env python3
"""Can these migrations run on a live jwallet? Reads them, needs no database.

    db/check.py [FILE...]              default: every file in db/migrations
    db/check.py --breaking [FILE...]   only what would break the version that is live

Two questions about every statement (db/README.md explains both):

  breaking   Does it take away something the running version, or the one we may have to go back
             to, still uses?
  rerun      Can the file be run again from the top? A run can be cut off halfway, and
             CockroachDB commits each schema change by itself.

When a statement is fine and this script cannot know it, say why on the line above it:

    -- safe: nothing has read this column since 0410
"""

import re
import sys
from pathlib import Path

MIGRATIONS = Path(__file__).resolve().parent / "migrations"
NAME = r'(?P<name>[\w."@]+)'

BREAKING = [
    (
        r"\bDROP\s+(TABLE|COLUMN|SCHEMA|TYPE|USER|ROLE|VIEW|SEQUENCE|FUNCTION|DATABASE)\b",
        "drops something that may be in use",
    ),
    (r"^DROP\s+INDEX\b", "a query of the live version may name this index (table@index), and would fail"),
    (r"\bRENAME\b", "renames something that may be in use"),
    (r"\bSET\s+NOT\s+NULL\b", "refuses rows that the live version may still write"),
    (r"\bALTER\s+COLUMN\s+\S+\s+(SET\s+DATA\s+)?TYPE\b", "changes the type of a column in use"),
    (r"\bDROP\s+DEFAULT\b", "refuses rows that the live version may still write"),
    (r"\bTRUNCATE\b", "deletes data in use"),
    (r"\bREVOKE\b", "takes away a permission that may be in use"),
]
RERUN = [
    (
        r"^CREATE\s+(UNIQUE\s+|INVERTED\s+)*(TABLE|INDEX|SCHEMA|DATABASE|SEQUENCE|TYPE|USER|ROLE|VIEW|MATERIALIZED\s+VIEW)\s+"
        r"(?!IF\s+NOT\s+EXISTS)",
        "needs IF NOT EXISTS",
    ),
    (r"\bADD\s+COLUMN\s+(?!IF\s+NOT\s+EXISTS)", "needs ADD COLUMN IF NOT EXISTS"),
    (
        r"\bDROP\s+(TABLE|COLUMN|INDEX|CONSTRAINT|VIEW|SCHEMA|TYPE|SEQUENCE|USER|ROLE)\s+(?!IF\s+EXISTS)",
        "needs IF EXISTS",
    ),
    (
        r"^INSERT\s+(?!.*\b(ON\s+CONFLICT|NOT\s+EXISTS|NOT\s+IN|EXCEPT)\b)",
        "needs ON CONFLICT DO NOTHING, or it adds the rows twice",
    ),
]
OK = re.compile(r"^\s*--\s*safe:\s*\S", re.I)


def statements(text: str):
    """(line, statement on one line without comments or quoted text, said to be safe) for each statement."""
    start, excused, body = 0, False, []
    quoted = False
    for number, line in enumerate(text.splitlines(), 1):
        if not quoted and not "".join(body).strip() and OK.match(line):
            excused = True
        bare = ""
        rest = line
        while rest:
            if quoted:
                end = rest.find("'")
                if end < 0:
                    break
                quoted, rest = False, rest[end + 1 :]
                continue
            found = re.search(r"'|--|;", rest)
            if not found:
                bare += rest
                break
            bare += rest[: found.start()]
            rest = rest[found.end() :]
            if found[0] == "--":
                break
            if found[0] == "'":
                quoted = True
                bare += "''"
                continue
            body.append(bare)
            bare = ""
            if statement := " ".join(" ".join(body).split()):
                yield start or number, statement, excused
            start, excused, body = 0, False, []
        if bare.strip() and not start:
            start = number
        body.append(bare + " ")
    if statement := " ".join(" ".join(body).split()):
        yield start, statement, excused


def problems(text: str, breaking_only: bool = False):
    """(line, what is wrong) for each statement that should not run on a live system."""
    dropped: set[str] = set()  # constraints this file drops first
    fresh: set[str] = set()  # tables this file makes, which nobody can use yet
    for line, sql, excused in statements(text):
        if made := re.match(rf"CREATE TABLE (IF NOT EXISTS )?{NAME}", sql, re.I):
            fresh.add(made["name"].lower())
        dropped |= {n.lower() for n in re.findall(r"DROP CONSTRAINT IF EXISTS (\w+)", sql, re.I)}
        if excused:
            continue
        table = re.match(rf"ALTER TABLE (IF EXISTS )?{NAME}", sql, re.I)
        if not (table and table["name"].lower() in fresh):
            revoked = re.match(r"REVOKE .+? ON (?:TABLE )?(.+?) FROM ", sql, re.I)
            only_new = revoked and {t.strip().lower() for t in revoked[1].split(",")} <= fresh
            for pattern, why in BREAKING:
                if re.search(pattern, sql, re.I) and not only_new:
                    yield line, f"breaking: {why}"
            for column in re.split(r",(?![^(]*\))", sql):
                if re.search(r"\bADD COLUMN\b", column, re.I) and re.search(r"\bNOT NULL\b", column, re.I):
                    if not re.search(r"\bDEFAULT\b|\bAS\s*\(", column, re.I):
                        yield line, "breaking: the live version does not fill in this column; give it a DEFAULT"
        if breaking_only:
            continue
        for pattern, why in RERUN:
            if re.search(pattern, sql, re.I) and not re.match(r"CREATE OR REPLACE", sql, re.I):
                yield line, f"rerun: {why}"
        for name in re.findall(r"ADD CONSTRAINT (?!IF NOT EXISTS)(\w+)", sql, re.I):
            if name.lower() not in dropped:
                yield line, f"rerun: needs ADD CONSTRAINT IF NOT EXISTS, or DROP CONSTRAINT IF EXISTS {name} before it"


def main(args: list[str]) -> int:
    breaking_only = "--breaking" in args
    files = [Path(a) for a in args if a != "--breaking"] or sorted(MIGRATIONS.glob("*.sql"))
    found = 0
    for file in files:
        if not re.match(r"\d{4}_[a-z0-9_]+\.sql$", file.name):
            print(f"{file}: name it 0123_what_it_does.sql", file=sys.stderr)
            found += 1
        for line, why in problems(file.read_text(), breaking_only):
            print(f"{file}:{line}: {why}", file=sys.stderr)
            found += 1
    if found:
        print("see db/README.md, or explain with a '-- safe: ...' line above the statement", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
