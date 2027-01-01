"""The lake at work while its database logins, which last 45 seconds here instead of an hour, are replaced again and again.

Started by test/lake/run.sh logins, which sets up the real Vault and the database with passwords of test/vault. Everything
the lake does goes through such a login: its changefeeds, reading the history, Iceberg's catalog in Spark. The changefeeds
have to outlive the logins they were started with.
"""

import json
import logging
import sys
import time
from pathlib import Path

import psycopg

sys.path.insert(0, str(Path(__file__).parents[2] / "python/lake/tests"))
from conftest import World  # noqa: E402

from jwallet_lake import engine, login  # noqa: E402
from jwallet_lake.audit import compare  # noqa: E402
from jwallet_lake.feeds import Feeds  # noqa: E402
from jwallet_lake.landing import Landing  # noqa: E402
from jwallet_lake.load import load  # noqa: E402
from jwallet_lake.settings import Settings  # noqa: E402
from jwallet_lake.store import Store  # noqa: E402

ROOT, SECONDS = sys.argv[1], 150


def main() -> int:
    logging.basicConfig(level="INFO", format="%(asctime)s %(message)s")
    logging.getLogger("py4j").setLevel("WARNING")
    settings = Settings(send_every=1, master="local[2]")
    store, landing = Store(settings.database), Landing(settings)
    feeds, users, loads, paid = Feeds(settings, landing), set(), 0, 0
    with psycopg.connect(ROOT, autocommit=True) as conn:
        world = World(conn)
        shop, buyer = world.shop(), world.buyer()
        spark = engine.start(settings)
        jobs, end = None, time.monotonic() + SECONDS
        while time.monotonic() < end:
            world.pay(shop, buyer, 1000)
            paid += 1
            loads += load(spark, store, feeds, landing) is not None
            users.add(login.of_process().current().user)
            alive = {job for (job,) in conn.execute("SELECT job_id FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running'")}
            jobs = jobs or alive
        until = world.now()
        while store.newest().at < until:
            load(spark, store, feeds, landing)
        spark = engine.logged_in(spark)
        cut = store.newest()
        payments = engine.read(spark, "payments", cut).count()
        rows, differences = compare(spark, store, cut)
        left = {user for (user,) in conn.execute("SELECT username FROM [SHOW USERS]")} & users
        feeds.stop(conn)
    found = {
        "logins": len(users), "still there": len(left), "loads": loads, "paid": paid, "in the lake": payments,
        "rows compared": rows, "differences": differences, "changefeeds that ended": len(jobs - alive),
    }  # fmt: skip
    print(json.dumps(found))
    good = len(users) >= 4 and len(left) <= 2 and payments == paid and not differences and jobs == alive and len(jobs) == 9
    print("good" if good else "NOT GOOD")
    return not good


if __name__ == "__main__":
    sys.exit(main())
