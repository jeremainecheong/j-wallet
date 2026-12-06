"""jwallet-loadgen: drive core with threads, then prove the ledger still counts.

    jwallet-loadgen probe
    jwallet-loadgen run --scenarios spread,hot-wallet --threads 16 --duration 15
    jwallet-loadgen compare report-3.14.json report-3.14t.json

Core address: --target or CORE_GRPC_TARGET (default localhost:50051).
Ledger check: --db or LOADGEN_DATABASE_URL, falling back to ADMIN_DATABASE_URL.
The exit status is 1 when any run is void, so CI fails on a broken invariant.
"""

import argparse
import json
import logging
import os
import sys
from pathlib import Path

from jwallet_common import runtime

from . import probe, report, runner
from .core import Core
from .scenarios import SCENARIOS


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
    p_run.add_argument("--target", default=os.environ.get("CORE_GRPC_TARGET", "localhost:50051"))
    p_run.add_argument("--db", default=os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL"))
    p_run.add_argument("--json", type=Path, help="write the report as JSON here")
    p_run.add_argument("--markdown", type=Path, help="write the report as Markdown here")
    p_run.add_argument("--no-probe", action="store_true")

    p_cmp = sub.add_parser("compare", help="compare report JSONs side by side")
    p_cmp.add_argument("reports", type=Path, nargs="+")

    args = parser.parse_args(argv)
    if args.command == "probe":
        print(json.dumps({**runner.environment(), **probe.run(args.threads)}, indent=2))
        return 0
    if args.command == "compare":
        print(report.compare(args.reports))
        return 0

    env = runner.environment()
    probe_result = None if args.no_probe else probe.run()
    core = Core(args.target)
    runs = [
        runner.run_scenario(core, name.strip(), args.db, args.threads, args.duration, args.wallets, args.seed)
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


if __name__ == "__main__":
    sys.exit(main())
