"""jwallet-loadgen: drive core with threads, then prove the ledger still counts.

    jwallet-loadgen probe
    jwallet-loadgen run --scenarios spread,hot-wallet --threads 16 --duration 15
    jwallet-loadgen api --journeys wallet-page,checkout-page,pay --threads 8
    jwallet-loadgen webhooks --threads 4
    jwallet-loadgen check --targets test/load/targets.json
    jwallet-loadgen fuzz --seeds 1,2,3 --duration 45
    jwallet-loadgen torture --target localhost:50051,localhost:50052 --break all
    jwallet-loadgen judge history.json
    jwallet-loadgen regions --cases singapore,cut
    jwallet-loadgen steady --rate 30 --duration 60 --burst 20:15:150
    jwallet-loadgen ramp --rates 75,150,300,600
    jwallet-loadgen history --sales 20000000 --books books.json
    jwallet-loadgen books
    jwallet-loadgen compare report-3.14.json report-3.14t.json

Core address: --target or CORE_GRPC_TARGET (default localhost:50051).
Ledger check: --db or LOADGEN_DATABASE_URL, falling back to ADMIN_DATABASE_URL.
The exit status is 1 when any run is void, so CI fails on a broken invariant.
"""

import argparse
import json
import logging
import os
import random
import sys
from pathlib import Path

from jwallet_common import runtime

from . import (
    edge,
    fuzz,
    looking_back,
    nemesis,
    nightly,
    probe,
    ramp,
    regions,
    report,
    runner,
    shops,
    steady,
    stores,
    subscriptions,
    targets,
    torture,
    verdict,
    verify,
    webhook_lag,
)
from .core import Core
from .scenarios import SCENARIOS

JOURNEYS = edge.JOURNEYS | shops.JOURNEYS | stores.JOURNEYS | subscriptions.JOURNEYS | looking_back.JOURNEYS


def main(argv: list[str] | None = None) -> int:
    logging.basicConfig(level=logging.WARNING, format="%(levelname)s %(message)s")
    parser = argparse.ArgumentParser(prog="jwallet-loadgen", description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)

    p_probe = sub.add_parser("probe", help="measure whether Python threads run in parallel here")
    p_probe.add_argument("--threads", type=int)

    p_run = sub.add_parser("run", help="run load scenarios and reconcile the ledger afterwards")
    p_run.add_argument("--scenarios", default="spread,hot-wallet", help=f"comma list of {', '.join(SCENARIOS)}")
    p_run.add_argument("--threads", type=int, default=16)
    p_run.add_argument("--duration", type=float, default=10.0, help="seconds of load per scenario")
    p_run.add_argument("--wallets", type=int, default=200)
    p_run.add_argument("--seed", type=int, default=1)
    p_run.add_argument("--orders", type=int, default=5_000, help="how many ready-orders makes beforehand")
    p_run.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
    p_run.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))
    p_run.add_argument("--json", type=Path, help="write the report as JSON here")
    p_run.add_argument("--markdown", type=Path, help="write the report as Markdown here")
    p_run.add_argument("--no-probe", action="store_true")

    p_api = sub.add_parser("api", help="time what buyers and merchants wait for, through edge_api")
    p_api.add_argument("--journeys", default=",".join(JOURNEYS), help=f"comma list of {', '.join(JOURNEYS)}")

    p_check = sub.add_parser("check", help="measure every journey that has a target and fail on a miss")
    p_check.add_argument("--targets", type=Path, required=True, help="JSON of limits, such as test/load/targets.json")
    for p in (p_api, p_check):
        p.add_argument("--threads", type=int, default=8)
        p.add_argument("--duration", type=float, default=5.0, help="seconds per journey")
        p.add_argument("--buyers", type=int, default=100)
        p.add_argument("--merchants", type=int, default=20)
        p.add_argument("--edge", default=os.environ.get("LOADGEN_EDGE_URL", "http://127.0.0.1:3001"))

    p_hooks = sub.add_parser("webhooks", help="time order commit to merchant webhook")
    p_hooks.add_argument("--threads", type=int, default=4)
    p_hooks.add_argument("--duration", type=float, default=10.0)
    p_hooks.add_argument(
        "--sink-delay-ms", type=float, default=100.0, help="how long a merchant's server takes to answer"
    )
    for p in (p_api, p_check, p_hooks):
        p.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
        p.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))
        p.add_argument("--json", type=Path, help="write the rows as JSON here")

    p_fuzz = sub.add_parser("fuzz", help="random, sabotaged money movements against a second set of books")
    p_fuzz.add_argument("--seeds", default="", help="comma list; default one new seed, printed so it can be repeated")
    p_fuzz.add_argument("--threads", type=int, default=16)
    p_fuzz.add_argument("--duration", type=float, default=45.0, help="seconds per seed")
    p_fuzz.add_argument("--disrupt", default="", help="shell command run during the test, such as one that kills core")
    p_fuzz.add_argument("--disrupt-every", type=float, default=20.0, help="seconds between disruptions")
    p_fuzz.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
    p_fuzz.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))
    p_fuzz.add_argument("--json", type=Path)

    p_tort = sub.add_parser("torture", help="break everything while money moves, and judge what every client saw")
    p_tort.add_argument("--seeds", default="", help="comma list; default one new seed")
    p_tort.add_argument("--threads", type=int, default=24)
    p_tort.add_argument("--duration", type=float, default=60.0, help="seconds per seed")
    p_tort.add_argument(
        "--break", dest="faults", default="", help=f"all, or a comma list of {', '.join(nemesis.KINDS)}"
    )
    p_tort.add_argument("--stack", default="../test/stress/stack.sh", help="command that starts and kills core")
    p_tort.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"), help="comma list")
    p_tort.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))
    p_tort.add_argument("--keep", type=Path, help="write each run's history here, as SEED.json")
    p_tort.add_argument("--only-history", action="store_true", help="do not also check the whole ledger")
    p_tort.add_argument("--rush", action="store_true", help="120 clients who mostly pay, so that payments are grouped")
    p_tort.add_argument("--regions", action="store_true", help="break the three regions of make regions instead")
    p_judge = sub.add_parser("judge", help="judge histories that torture kept")
    p_judge.add_argument("histories", type=Path, nargs="+")

    p_regions = sub.add_parser("regions", help="lose whole regions while customers pay (needs make regions)")
    p_regions.add_argument("--cases", default=",".join(regions.CASES), help=f"comma list of {', '.join(regions.CASES)}")
    p_regions.add_argument("--rate", type=float, default=20.0, help="payments and transfers per second")
    p_regions.add_argument("--before", type=float, default=10.0, help="seconds")
    p_regions.add_argument("--away", type=float, default=30.0, help="seconds without the region")
    p_regions.add_argument("--after", type=float, default=20.0, help="seconds after it is back")
    p_regions.add_argument("--seed", type=int, default=1)
    p_regions.add_argument("--db", required=True, help="one URL per region, comma separated")
    p_regions.add_argument("--check", type=Path, default=Path("../db/regions_check.sql"))
    p_regions.add_argument("--json", type=Path)
    p_regions.add_argument("--timeline", type=Path, help="when every request was asked and confirmed, for /demo/region")

    p_steady = sub.add_parser("steady", help="everyday traffic at a fixed pace, with bursts and faults if asked")
    p_steady.add_argument("--rate", type=float, default=30.0, help="requests per second")
    p_steady.add_argument("--duration", type=float, default=60.0)
    p_steady.add_argument("--burst", help="START:SECONDS:RATE, such as 20:15:150")
    p_steady.add_argument("--hot-share", type=float, default=0.0, help="part of the sales that go to one shop, 0 to 1")
    p_steady.add_argument("--event", action="append", default=[], help="SECONDS:COMMAND to run on the way; repeatable")
    p_steady.add_argument("--watch", type=Path, help="directory of <service>.pid files whose memory to follow")
    p_steady.add_argument("--threads", type=int, default=128, help="how many requests may be waiting at once")
    p_steady.add_argument("--buyers", type=int, default=100)
    p_steady.add_argument("--merchants", type=int, default=20)
    p_steady.add_argument("--seed", type=int, default=1)
    p_steady.add_argument("--edge", default=os.environ.get("LOADGEN_EDGE_URL", "http://127.0.0.1:3001"))
    p_steady.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
    p_steady.add_argument(
        "--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL")
    )
    p_steady.add_argument("--json", type=Path)

    p_ramp = sub.add_parser("ramp", help="more and more traffic: the highest load, what runs out, and what then")
    p_ramp.add_argument("--rates", default="75,150,200,250,300,450,600", help="requests per second, one pace at a time")
    p_ramp.add_argument("--seconds", type=float, default=8.0, help="how long each pace lasts")
    p_ramp.add_argument("--threads", type=int, default=3000, help="how many requests may be waiting at once")
    p_ramp.add_argument("--buyers", type=int, default=100)
    p_ramp.add_argument("--merchants", type=int, default=20)
    p_ramp.add_argument("--edge", default=os.environ.get("LOADGEN_EDGE_URL", "http://127.0.0.1:3001"))
    p_ramp.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
    p_ramp.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))
    p_ramp.add_argument("--json", type=Path)

    p_hist = sub.add_parser("history", help="fill an empty database with years of books (test/load/README.md)")
    p_hist.add_argument("--buyers", type=int, default=2_000_000)
    p_hist.add_argument("--sales", type=int, default=40_000_000)
    p_hist.add_argument("--shops", type=int, default=20_000)
    p_hist.add_argument("--transfers", type=int, default=3_000_000)
    p_hist.add_argument("--days", type=int, default=730)
    p_hist.add_argument("--host", default="127.0.0.1", help="this machine, as the database server sees it")
    p_hist.add_argument("--books", type=Path, required=True, help="write who to sign in as here")
    p_books = sub.add_parser("books", help="add up the whole ledger: does every journal and every balance agree?")
    p_night = sub.add_parser("nightly", help="do and time the work nobody waits for, until nothing is left of it")
    p_night.add_argument("--minutes", type=float, default=120, help="at most, for each job")
    for p in (p_hist, p_books, p_night):
        p.add_argument("--edge", default=os.environ.get("LOADGEN_EDGE_URL", "http://127.0.0.1:3001"))
        p.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
        p.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))

    p_cmp = sub.add_parser("compare", help="compare report JSONs side by side")
    p_cmp.add_argument("reports", type=Path, nargs="+")

    args = parser.parse_args(argv)
    if args.command == "probe":
        print(json.dumps({**runner.environment(), **probe.run(args.threads)}, indent=2))
        return 0
    if args.command == "compare":
        print(report.compare(args.reports))
        return 0

    if args.command == "history":
        from . import history  # numpy, which nothing else here needs

        size = history.Size(args.buyers, args.sales, args.shops, args.transfers, args.days)
        history.run(Core(args.target), edge.Edge(args.edge), args.db, size, args.host, args.books)
        return 0
    if args.command == "nightly":
        return 0 if nightly.run(Core(args.target), args.minutes) else 1
    if args.command == "books":
        with verify.connect(args.db) as conn:
            problems = verify.ledger_problems(conn)
        print("\n".join(problems) or "Every journal sums to zero and every balance is the sum of its postings.")
        return 1 if problems else 0
    if args.command == "fuzz":
        if not args.db:
            parser.error("fuzz needs --db or LOADGEN_DATABASE_URL")
        return fuzz_command(args)
    if args.command == "torture":
        if not args.db:
            parser.error("torture needs --db or LOADGEN_DATABASE_URL")
        return torture_command(args)
    if args.command == "judge":
        verdicts = {path: verdict.judge(torture.load(path)) for path in args.histories}
        for path, found in verdicts.items():
            print(f"{path}: {found.checked}", *(found.problems or ["nothing wrong"]), sep="\n  ")
        return 0 if all(found.ok for found in verdicts.values()) else 1
    if args.command == "regions":
        return regions_command(args)
    if args.command == "steady":
        if not args.db:
            parser.error("steady needs --db or LOADGEN_DATABASE_URL")
        return steady_command(args)
    if args.command == "ramp":
        if not args.db:
            parser.error("ramp needs --db or LOADGEN_DATABASE_URL")
        return ramp_command(args)
    if args.command in ("api", "check", "webhooks"):
        if args.command != "webhooks" and not args.db:
            parser.error(f"{args.command} needs --db or LOADGEN_DATABASE_URL: runs that move money are reconciled")
        return edge_command(args)

    env = runner.environment()
    probe_result = None if args.no_probe else probe.run()
    core = Core(args.target)
    runs = [
        runner.run_scenario(
            core, name.strip(), args.db, args.threads, args.duration, args.wallets, args.seed, args.orders
        )
        for name in args.scenarios.split(",")
        if name.strip()
    ]
    doc = report.to_json(env, probe_result, runs, runtime.gil_enabled())
    markdown = report.to_markdown(doc)
    print(markdown)
    if args.json:
        args.json.write_text(json.dumps(doc, indent=2))
    if args.markdown:
        args.markdown.write_text(markdown)
    return 1 if any(r["status"] == "VOID" for r in doc["runs"]) else 0


def fuzz_command(args: argparse.Namespace) -> int:
    seeds = [int(s) for s in args.seeds.split(",") if s.strip()] or [random.SystemRandom().randrange(1_000_000)]
    core, rows = Core(args.target), []
    for seed in seeds:
        rows.append(fuzz.run(core, args.db, seed, args.duration, args.threads, args.disrupt, args.disrupt_every))
        print(report.fuzz_markdown(rows[-1]), flush=True)
    if args.json:
        args.json.write_text(json.dumps(rows, indent=2))
    return 1 if any(r["problems"] for r in rows) else 0


def regions_command(args: argparse.Namespace) -> int:
    rows, timelines, check = [], {}, args.check.read_text()
    for case in args.cases.split(","):
        rows.append(
            regions.run(case, args.db.split(","), check, args.rate, args.before, args.away, args.after, args.seed)
        )
        timelines[case] = rows[-1].pop("timeline")
        print(json.dumps(rows[-1]), file=sys.stderr, flush=True)
    print(regions.markdown(rows))
    if args.json:
        args.json.write_text(json.dumps(rows, indent=2))
    if args.timeline:
        args.timeline.write_text(json.dumps(timelines))
    return 1 if any(r["problems"] for r in rows) else 0


def torture_command(args: argparse.Namespace) -> int:
    seeds = [int(s) for s in args.seeds.split(",") if s.strip()] or [random.SystemRandom().randrange(1_000_000)]
    breakers = regions.RegionNemesis if args.regions else nemesis.Nemesis
    kinds = list(breakers.KINDS) if args.faults == "all" else [k for k in args.faults.split(",") if k]
    start = "make regions" if args.regions else "make copies"
    if kinds and (why_not := nemesis.possible(breakers.servers.values(), start)):
        sys.exit(why_not)
    cores = [Core(target) for target in args.target.split(",")]
    if args.keep:
        args.keep.mkdir(parents=True, exist_ok=True)
    good = True
    for seed in seeds:
        breaker = breakers(args.stack, kinds, random.Random(seed)) if kinds else None
        keep = args.keep / f"{seed}.json" if args.keep else None
        found, facts = torture.run(cores, args.db, seed, args.duration, args.threads, breaker, keep,
                                   not args.only_history, args.rush)  # fmt: skip
        print(torture.markdown(found, facts), flush=True)
        good &= found.ok
    return 0 if good else 1


def steady_command(args: argparse.Namespace) -> int:
    burst = tuple(float(x) for x in args.burst.split(":")) if args.burst else None
    events = [(float(at), command) for at, _, command in (e.partition(":") for e in args.event)]
    plan = steady.Plan(args.rate, args.duration, burst, args.hot_share, events, args.watch)
    api = edge.Edge(args.edge)
    row = steady.run(Core(args.target), api, args.db, plan, args.threads, args.buyers, args.merchants, args.seed)
    print(report.steady_markdown(row))
    if args.json:
        args.json.write_text(json.dumps(row, indent=2))
    return 1 if row["problems"] else 0


def ramp_command(args: argparse.Namespace) -> int:
    rates = [float(r) for r in args.rates.split(",")]
    api = edge.Edge(args.edge)
    result = ramp.run(Core(args.target), api, args.db, rates, args.seconds, args.threads, args.buyers, args.merchants)
    print(ramp.markdown(result))
    if args.json:
        args.json.write_text(json.dumps(result, indent=2))
    return 1 if result["problems"] else 0


def edge_command(args: argparse.Namespace) -> int:
    core = Core(args.target)
    limits = targets.load(args.targets, {*JOURNEYS, "webhooks"}) if args.command == "check" else {}
    if args.command == "webhooks":
        rows = [webhook_lag.run(core, args.threads, args.duration, sink_delay_s=args.sink_delay_ms / 1000)]
    else:
        names = list(limits) if limits else [n.strip() for n in args.journeys.split(",") if n.strip()]
        rows = journeys(core, args, [n for n in names if n != "webhooks"])
        if "webhooks" in names:
            rows.append(webhook_lag.run(core, 4, args.duration, sink_delay_s=0.1))
    print(report.journeys_markdown(rows, args.threads))
    if args.json:
        args.json.write_text(json.dumps(rows, indent=2))
    if limits:
        missed = [miss for row in rows for miss in targets.misses(row, limits[row["journey"]])]
        print("\n".join(f"- MISSED {miss}" for miss in missed) or "Every target met.")
        return 1 if missed else 0
    return 1 if any(r["status"] == "VOID" or r["failed"] for r in rows) else 0


def journeys(core: Core, args: argparse.Namespace, names: list[str]) -> list[dict]:
    if not names:
        return []
    api = edge.Edge(args.edge)
    world = edge.World.build(core, api, args.buyers, args.merchants, orders_each=100, threads=16)
    world.journeys = JOURNEYS
    rows = []
    for name in names:
        row = edge.run(core, api, world, name, args.db, args.threads, args.duration)
        rows.append(row)
        took = row["latency_ms"]
        print(f"{name}: p50 {took['p50']:.0f} ms, p99 {took['p99']:.0f} ms", file=sys.stderr, flush=True)
    return rows


if __name__ == "__main__":
    sys.exit(main())
