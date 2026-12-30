#!/usr/bin/env python3
"""Checks every model here with TLC, then breaks each one on purpose and expects TLC to notice.

    proofs/check.py                 everything (make prove)
    proofs/check.py payouts         only what has this in its name
    proofs/check.py --show NAME     also print the steps that lead to the fault

A model that holds shows the design is right within its small world. A mistake that is not caught shows
that the model is blind to it, so both kinds of run have to end as expected. Needs Java 11 or newer.
"""

import argparse
import hashlib
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOLS_URL = "https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar"
TOOLS_SHA256 = "936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88"


@dataclass(frozen=True)
class Run:
    name: str
    module: str
    config: str
    broken: str = ""  # the mistake to make, or none
    says: str = ""  # the mistake in words
    breaks: tuple[str, ...] = ()  # invariants, any of which may be the first that TLC finds broken
    sizes: dict[str, str] = field(default_factory=dict)  # constants that differ from the config


ONE = {"Payouts": "{p1}", "Earned": "1", "Tries": "2"}

HOLDS = [
    Run("transfers", "RequestsMC", "transfers.cfg"),
    Run("payments and refunds", "RequestsMC", "payments.cfg"),
    Run("everybody is answered", "RequestsMC", "answers.cfg"),
    Run("card payments", "CardPayments", "card-payments.cfg"),
    Run("one payout", "Payouts", "payouts.cfg", sizes=ONE),
    Run("payments in batches", "Batches", "batches.cfg"),
    Run("moving a shop", "Moves", "moves.cfg"),
    Run("two payouts", "Payouts", "payouts.cfg", sizes={"Asks": "1", "Tries": "1", "Crashes": "0"}),
]
MISTAKES = [
    Run("transfers", "RequestsMC", "transfers.cfg", "no_key", "a repeat is not recognised", ("MovedAtMostOnce",)),
    Run(
        "transfers",
        "RequestsMC",
        "transfers.cfg",
        "key_later",
        "the key is stored after the money moved, not with it",
        ("MovedAtMostOnce",),
    ),
    Run(
        "transfers",
        "RequestsMC",
        "transfers.cfg",
        "forgotten_refusal",
        "a refusal is not stored (our own fault until PR 118)",
        ("NoIsFinal", "OneAnswer"),
    ),
    Run("transfers", "RequestsMC", "transfers.cfg", "no_floor", "the balance is not checked", ("NoWalletBelowZero",)),
    Run(
        "transfers",
        "RequestsMC",
        "transfers.cfg",
        "stale_read",
        "the balance is read without a lock",
        ("NoWalletBelowZero",),
    ),
    Run(
        "payments and refunds",
        "RequestsMC",
        "payments.cfg",
        "stale_read",
        "the order is read without a lock",
        ("PaidOnce", "RefundsWithinPaid", "NoWalletBelowZero"),
    ),
    Run(
        "card payments",
        "CardPayments",
        "card-payments.cfg",
        "trust_declines",
        "a webhook's decline reopens the order",
        ("BuyerPaysOnce",),
    ),
    Run(
        "card payments",
        "CardPayments",
        "card-payments.cfg",
        "leave_declined_open",
        "a declined card payment is not cancelled at Stripe",
        ("BuyerPaysOnce",),
    ),
    Run(
        "card payments",
        "CardPayments",
        "card-payments.cfg",
        "order_not_held",
        "a second card may start while one is open",
        ("BuyerPaysOnce",),
    ),
    Run(
        "one payout",
        "Payouts",
        "payouts.cfg",
        "bad_key_is_no",
        '"bad API key" is taken for "no" (our own fault, found while writing this model)',
        ("ReleasedIsBack", "NeverPaidTwice"),
        ONE,
    ),
    Run(
        "one payout",
        "Payouts",
        "payouts.cfg",
        "no_stripe_key",
        "calls to Stripe carry no key and are only looked up first",
        ("OnePayoutAtStripe", "NeverPaidTwice", "ReleasedIsBack", "BooksMatchStripe"),
        ONE,
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "early_yes",
        "people are told before the commit",
        ("YesIsTrue", "NoIsFinal"),
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "same_balance_for_all",
        "every payment in a batch is checked against the same balance",
        ("NoWalletBelowZero",),
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "same_key_in_batch",
        "one key twice in a batch is not noticed",
        ("MovedAtMostOnce", "NoIsFinal"),
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "keys_read_early",
        "keys are looked up before the wallets are locked, and not again",
        ("MovedAtMostOnce", "NoIsFinal", "YesIsTrue"),
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "unsure_is_no",
        '"commit not confirmed" is taken for "no"',
        ("NoIsFinal",),
    ),
    Run(
        "moving a shop",
        "Moves",
        "moves.cfg",
        "copy_goes_on",
        "a mover that slept through a switch may still write (our own fault, found while writing this model)",
        ("NothingLost",),
    ),
    Run(
        "moving a shop",
        "Moves",
        "moves.cfg",
        "number_not_used_up",
        "a switch is undone without using up its number on the new side",
        ("OneOpen", "NothingLost"),
    ),
    Run(
        "moving a shop",
        "Moves",
        "moves.cfg",
        "not_waiting",
        "the new side opens before the copy has the last payments",
        ("NothingLost",),
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "halves_read_once",
        "each half of a split batch goes by what was read for the whole",
        ("MovedAtMostOnce", "NoWalletBelowZero", "PaidOnce", "NoIsFinal", "YesIsTrue"),
    ),
    Run(
        "payments in batches",
        "Batches",
        "batches.cfg",
        "all_failed",
        "the second half of a split batch fails, and the first is told that nothing happened",
        ("NoIsFinal",),
    ),
]


def tools() -> Path:
    path = Path(os.environ.get("TLA2TOOLS", Path.home() / ".cache/jwallet/tla2tools-1.7.4.jar"))
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        part = path.with_suffix(".part")
        urllib.request.urlretrieve(TOOLS_URL, part)
        part.rename(path)
    if hashlib.sha256(path.read_bytes()).hexdigest() != TOOLS_SHA256:
        sys.exit(f"{path} is not the TLC 1.7.4 we expect; delete it and run again")
    return path


def config(run: Run) -> str:
    text = (HERE / run.config).read_text()
    for name, value in {**run.sizes, **({"Broken": f'"{run.broken}"'} if run.broken else {})}.items():
        text, found = re.subn(rf"^(\s+{name} =).*$", rf"\1 {value}", text, flags=re.MULTILINE)
        assert found == 1, f"{run.config} has no constant {name}"
    # Only invariants can show a mistake; the slower question whether things end is asked of the real design.
    return re.sub(r"^PROPERTY.*\n", "", text, flags=re.MULTILINE) if run.broken else text


def check(run: Run, jar: Path) -> tuple[Run, str | None, int, int, float, str]:
    """The invariant that broke (None: all hold), distinct states, depth, seconds, and TLC's words."""
    started = time.monotonic()
    with tempfile.TemporaryDirectory() as scratch:
        cfg = Path(scratch) / "model.cfg"
        cfg.write_text(config(run))
        # TLC unpacks its own modules into the temporary folder, where parallel runs would trip over each other.
        command = [
            "java",
            f"-Djava.io.tmpdir={scratch}",
            "-XX:+UseParallelGC",
            "-Xmx3g",
            "-cp",
            str(jar),
            "tlc2.TLC",
            "-workers",
            "1",
        ]
        done = subprocess.run(
            [*command, "-metadir", scratch, "-config", str(cfg), run.module],
            check=False,
            cwd=HERE,
            capture_output=True,
            text=True,
        )
    out = done.stdout
    broke = re.search(r"Invariant (\w+) is violated|(Temporal properties) were violated", out)
    if not broke and "Model checking completed. No error has been found." not in out:
        sys.exit(f"TLC could not check {run.name} {run.broken}:\n{out[-3000:]}\n{done.stderr[-1000:]}")
    states = re.findall(r"([\d,]+) distinct states found", out)
    depth = re.search(r"depth of the complete state graph search is (\d+)", out)
    steps = len(re.findall(r"^State \d+:", out, flags=re.MULTILINE))
    return (
        run,
        (broke[1] or broke[2]) if broke else None,
        int(states[-1].replace(",", "")) if states else 0,
        int(depth[1]) if depth else steps,
        time.monotonic() - started,
        out,
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("only", nargs="?", default="")
    parser.add_argument("--show", action="store_true", help="print TLC's steps to each fault")
    args = parser.parse_args()
    jar = tools()
    wanted = [r for r in HOLDS + MISTAKES if args.only in f"{r.name} {r.broken}"]
    bad = 0
    with ThreadPoolExecutor(max(1, (os.cpu_count() or 2) - 1)) as pool:
        for run, broke, states, depth, seconds, out in pool.map(lambda r: check(r, jar), wanted):
            as_expected = broke in run.breaks if run.broken else broke is None
            bad += not as_expected
            what = f"{run.name}, broken: {run.says}" if run.broken else run.name
            found = (
                f"{broke} breaks after {depth - 1} steps" if broke else f"holds in all {states:,} states, {depth} deep"
            )
            print(f"{'ok ' if as_expected else 'BAD'}  {what}: {found} ({seconds:.0f} s)", flush=True)
            if broke and (args.show or not as_expected):
                print(out[out.index("Error:") :])
    print(f"{len(wanted) - bad} of {len(wanted)} as expected")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
