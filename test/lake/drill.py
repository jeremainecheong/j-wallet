"""Kills the lake's loader, its storage and its changefeeds while shops sell, and then compares every row.

    make lake-drill

Payments go into a real database for a few minutes, some orders wait and are paid later, and people leave. Meanwhile the
loader is killed without warning in the middle of loads, the storage is killed under it and under the database's changefeeds,
a changefeed is cancelled, and the database is frozen for a while. At the end everything is left alone for one load, and
then each table must say the same as the database did at that moment: nothing missing, nothing twice, nobody named
who left.
"""

import argparse
import os
import random
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

import psycopg

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "python/lake/tests"))
from conftest import ROOT, Lake, World  # noqa: E402

COMPOSE = ["docker", "compose", "-f", str(HERE / "docker-compose.yml")]


def compose(*command: str) -> None:
    subprocess.run([*COMPOSE, *command], check=True, capture_output=True)


class Shops(threading.Thread):
    """One till: sells, leaves orders open, pays them later, and now and then a customer goes for good."""

    def __init__(self, seed: int, over: threading.Event):
        super().__init__(daemon=True)
        self.dice, self.over, self.paid, self.left = random.Random(seed), over, 0, []

    def run(self) -> None:
        with psycopg.connect(ROOT, autocommit=True) as conn:
            world = World(conn)
            shops, buyers, waiting = [world.shop() for _ in range(3)], [world.buyer() for _ in range(10)], []
            while not self.over.wait(0.02):
                shop, buyer, dice = self.dice.choice(shops), self.dice.choice(buyers), self.dice.random()
                if dice < 0.15:
                    amount = self.dice.randrange(100, 9000)
                    waiting.append((shop, amount, world.order(shop[0], amount)))
                elif dice < 0.3 and waiting:
                    shop, amount, order = waiting.pop(0)
                    world.pay(shop, buyer, amount, order=order)
                    self.paid += 1
                elif dice < 0.32 and len(buyers) > 3:
                    buyers.remove(buyer)
                    world.leaves(buyer)
                    self.left += [str(buyer[0]), str(buyer[1])]
                    buyers.append(world.buyer())
                else:
                    world.pay(shop, buyer, self.dice.randrange(100, 9000))
                    self.paid += 1


class Loader:
    def __init__(self, log: Path):
        self.log, self.kills = log, 0
        self.env = os.environ | {
            "LAKE_DATABASE_URL": ROOT.replace("root@", "python_lake@"),
            "LAKE_STORAGE_URL": "http://localhost:8390",
            "LAKE_SEND_EVERY": "1",
            "LAKE_LEASE_SECONDS": "10",  # how long the next one waits for one that was killed
            "LAKE_SPARK_LOG_LEVEL": "OFF",
            "LAKE_SPARK_MASTER": "local[2]",
        }
        self.start()

    def start(self) -> None:
        self.process = subprocess.Popen(
            ["jwallet-lake", "follow", "--every", "1"], env=self.env, start_new_session=True,
            stdout=self.log.open("a"), stderr=subprocess.STDOUT,
        )  # fmt: skip

    def kill(self) -> None:
        os.killpg(self.process.pid, signal.SIGKILL)
        self.process.wait()
        self.kills += 1


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rounds", type=int, default=2, help="how often everything is broken once (about a minute each)")
    parser.add_argument("--seed", type=int, default=int(time.time()) % 10000)
    args = parser.parse_args()
    dice = random.Random(args.seed)
    print(f"seed {args.seed}", flush=True)
    log = Path("/tmp/lake-drill.log")
    log.write_text("")
    over = threading.Event()
    with psycopg.connect(ROOT, autocommit=True) as conn:
        world = World(conn)
        tills = [Shops(args.seed * 10 + n, over) for n in range(3)]
        for till in tills:
            till.start()
        loader = Loader(log)

        def after_a_load() -> None:
            """Somewhere in the next one. A load takes about ten seconds, or some minutes on GitHub's two processors."""
            newest = conn.execute("SELECT max(cut) FROM lake.cuts").fetchone()
            deadline = time.monotonic() + 420
            while conn.execute("SELECT max(cut) FROM lake.cuts").fetchone() == newest and time.monotonic() < deadline:
                time.sleep(0.1)
            time.sleep(1 + dice.random() * 9)

        for _ in range(args.rounds):
            after_a_load()
            loader.kill()
            loader.start()
            after_a_load()
            compose("kill", "lake-storage")
            time.sleep(4)
            compose("up", "-d", "--wait", "lake-storage")
            jobs = conn.execute("SELECT job_id FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running'").fetchall()
            if jobs:
                conn.execute(f"CANCEL JOB {dice.choice(jobs)[0]}")
            compose("pause", "cockroach")
            time.sleep(3)
            compose("unpause", "cockroach")
        over.set()
        for till in tills:
            till.join(30)
        loader.kill()
        lines = log.read_text().splitlines()
        loads = sum("INFO jwallet_lake.follow loaded" in line for line in lines)
        failed = sum("a load failed" in line for line in lines)
        refused = [line for line in lines if "refused what arrived" in line]
        conn.execute("DELETE FROM lake.lease")  # the killed loader's, instead of waiting for it to run out
        lake = Lake()
        lake.catch_up(world)
        from jwallet_lake.audit import compare

        rows, differences = compare(lake.spark, lake.store, lake.store.newest())
    paid, gone = sum(till.paid for till in tills), sum(len(till.left) // 2 for till in tills)
    print(f"{paid} payments, {gone} people left; the loader finished {loads} loads, was killed {loader.kills} times "
          f"and repeated {failed} that failed; {args.rounds} times each the storage was killed, a changefeed cancelled "
          f"and the database frozen")  # fmt: skip
    print(f"{rows} rows compared, {len(differences)} differences")
    for line in [*refused[:3], *differences[:5]]:
        print(line)
    if differences or refused or not loads:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
