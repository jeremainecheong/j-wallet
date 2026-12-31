#!/usr/bin/env python3
"""Where the processor time went: a table from Pyroscope, for a terminal, a pull request or a before and after.

    observability/profile.py                      every service, and the database by statement
    observability/profile.py --service core       core line by line
    observability/profile.py --service core --under OrdersService#pay_with_wallet
    observability/profile.py --minutes 5 --until 10    from 15 to 10 minutes ago
"""

import argparse
import collections
import json
import os
import time
import urllib.error
import urllib.request

CPU = "process_cpu:cpu:nanoseconds:cpu:nanoseconds"
SERVER = os.environ.get("PYROSCOPE_URL", "http://localhost:4040")


def ask(what: str, **body) -> dict:
    request = urllib.request.Request(
        f"{SERVER}/querier.v1.QuerierService/{what}", json.dumps(body).encode(), {"content-type": "application/json"}
    )
    with urllib.request.urlopen(request, timeout=60) as answer:
        return json.load(answer)


def seconds_by(label: str, selector: str, span: dict) -> list[tuple[str, float]]:
    """Processor seconds for each value of a label, most first."""
    # A step also adds up what came before its beginning, so the first one would reach back too far.
    later = span | {"start": span["start"] + 15_000}
    found = ask("SelectSeries", profileTypeID=CPU, labelSelector=selector, groupBy=[label], step=15, **later)
    sums = [
        (next((it["value"] for it in series.get("labels", [])), "(none)"), sum(p.get("value", 0) for p in series["points"]))
        for series in found.get("series", [])
    ]
    return sorted(((name, total / 1e9) for name, total in sums), key=lambda it: -it[1])


def functions(selector: str, span: dict, under: str | None = None) -> tuple[float, dict[str, float], dict[str, float]]:
    """All seconds, those in each function itself, and those in it and what it called."""
    graph = ask("SelectMergeStacktraces", profileTypeID=CPU, labelSelector=selector, maxNodes=200_000, **span).get("flamegraph")
    if not graph:
        return 0.0, {}, {}
    return add_up(graph["names"], [[int(v) for v in level["values"]] for level in graph["levels"]], under)


def add_up(names: list[str], levels: list[list[int]], under: str | None = None) -> tuple[float, dict[str, float], dict[str, float]]:
    """Each level is boxes of four numbers: the gap to the box before, width, width of its own, name."""
    own: dict[str, float] = collections.Counter()
    whole: dict[str, float] = collections.Counter()
    total = 0.0
    above: list[tuple[int, int, frozenset]] = [(0, 1 << 62, frozenset())]
    for level in levels[1:]:  # the first is only the sum
        here, at, parent = [], 0, 0
        for i in range(0, len(level), 4):
            gap, width, mine, name = level[i : i + 4]
            at += gap
            while parent + 1 < len(above) and above[parent][1] <= at:
                parent += 1
            callers = above[parent][2]
            if callers or not under or under in names[name]:
                total += 0 if callers else width / 1e9
                own[names[name]] += mine / 1e9
                # A function that calls itself is counted once.
                if name not in callers:
                    whole[names[name]] += width / 1e9
                callers = callers | {name}
            here.append((at, at + width, callers))
            at += width
        above = here
    return total, own, whole


def table(title: str, rows: list[tuple[str, float]], total: float, top: int) -> None:
    print(f"\n{title}\n")
    for name, spent in rows[:top]:
        print(f"{spent:9.1f} s {spent / total:6.1%}  {' '.join(name.split())}")


def main() -> None:
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--service", help="core, edge-api, cockroach and so on; all of them if left out")
    options.add_argument("--under", metavar="FUNCTION", help="only what runs below functions with this in their name")
    options.add_argument("--minutes", type=float, default=5)
    options.add_argument("--until", type=float, default=0, metavar="MINUTES_AGO")
    options.add_argument("--top", type=int, default=25)
    chosen = options.parse_args()
    end = time.time() - chosen.until * 60
    span = {"start": int((end - chosen.minutes * 60) * 1000), "end": int(end * 1000)}

    if not chosen.service:
        services = seconds_by("service_name", "{}", span)
        total = sum(spent for _, spent in services)
        if not total:
            raise SystemExit("No profiles from that time. Is the stack running with profiles on (make observe)?")
        table("Processor time by service", services, total, chosen.top)
        chosen.service = "cockroach"

    selector = f"{{service_name={json.dumps(chosen.service)}}}"
    total, own, whole = functions(selector, span, chosen.under)
    what = " under ".join(filter(None, [chosen.service, chosen.under]))
    if not total:
        raise SystemExit(f"No profiles of {what} from that time.")
    print(f"\n{what}: {total:.1f} processor seconds in {chosen.minutes:g} minutes")
    if not chosen.under:
        statements = seconds_by("statement", selector, span)
        if len(statements) > 1:
            table("By statement", statements, sum(spent for _, spent in statements), chosen.top)
    table("In the function itself", sorted(own.items(), key=lambda it: -it[1]), total, chosen.top)
    table("With everything it calls", sorted(whole.items(), key=lambda it: -it[1]), total, chosen.top)


if __name__ == "__main__":
    try:
        main()
    except urllib.error.URLError as error:
        raise SystemExit(f"Pyroscope does not answer at {SERVER}: {error}") from error
