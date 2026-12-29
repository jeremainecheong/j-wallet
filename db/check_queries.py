"""Finds queries that read a whole table and would crawl once it is large. See check_queries.sh.

check_queries.py grow     reads information_schema.columns as TSV, prints SQL that makes the database plan
                          as if every table held twenty million rows
check_queries.py report   reads the full scans it then chose, and fails on those that queries_allowed.txt
                          does not explain
"""

import json
import re
import sys
from pathlib import Path

ROWS = 20_000_000
# Columns with a handful of different values, whatever the size of the table.
FEW = set(
    "status kind type currency method mode role purpose owner_type operation country relationship event_type "
    "template topic intent".split()
)
ALLOWED = Path(__file__).with_name("queries_allowed.txt")


def distinct(column: str, kind: str) -> int:
    if column in FEW or kind == "boolean":
        return 8
    if kind.startswith("timestamp"):
        return ROWS // 4
    return ROWS // 10 if kind in ("uuid", "text") else 50


def grow(lines: list[str]) -> str:
    tables: dict[str, list[dict]] = {}
    for line in lines:
        schema, table, column, kind = line.rstrip("\n").split("\t")
        tables.setdefault(f'{schema}."{table}"', []).append(
            {
                "columns": [column],
                "created_at": "2030-01-01 00:00:00.000000",
                "row_count": ROWS,
                "distinct_count": distinct(column, kind),
                "null_count": 0,
                "avg_size": 16,
                "histo_col_type": "",
            }
        )
    turn_off = "SET CLUSTER SETTING sql.stats.automatic_collection.enabled = false;\n"
    return turn_off + "\n".join(f"ALTER TABLE {t} INJECT STATISTICS '{json.dumps(s)}';" for t, s in tables.items())


def allowed(text: str) -> list[re.Pattern]:
    """Each paragraph of the file: a # line that says why, then regular expressions, one a line."""
    patterns, reason = [], False
    for line in text.splitlines():
        if not line.strip():
            reason = False
        elif line.startswith("#"):
            reason = True
        elif not reason:
            raise SystemExit(f"{ALLOWED.name}: say why above {line!r}")
        else:
            patterns.append(re.compile(line))
    return patterns


def unexplained(queries: list[str], patterns: list[re.Pattern]) -> list[str]:
    # cockroach puts quotes around a query that has any, and doubles those.
    plain = (q[1:-1].replace('""', '"') if q.startswith('"') else q for q in (query.strip() for query in queries))
    return sorted({query for query in plain if query and not any(p.search(query) for p in patterns)})


if __name__ == "__main__":
    if sys.argv[1:] == ["grow"]:
        print(grow(sys.stdin.readlines()))
    elif sys.argv[1:] == ["report"]:
        found = unexplained(sys.stdin.readlines(), allowed(ALLOWED.read_text()))
        for query in found:
            print(f"reads a whole table: {query}\n")
        if found:
            sys.exit(f"{len(found)} queries need an index, or a reason in db/{ALLOWED.name}")
        print("no query reads a whole table that grows with the number of customers")
    else:
        sys.exit(__doc__)
