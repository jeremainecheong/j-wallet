"""A service at work, as the Python services are: reads from several threads through jwallet_common.db.
Prints a line for each thing it did: when, what, how long, as whom."""

import signal
import sys
import threading
import time

import psycopg
from jwallet_common import db
from psycopg_pool import PoolTimeout

stop = threading.Event()
signal.signal(signal.SIGTERM, lambda *_: stop.set())
pool = db.pool(max_size=4)


def work() -> None:
    while not stop.wait(0.03):
        began = time.time()
        try:
            with pool.connection(timeout=5) as conn:
                # As the money checks do: a moment in the past, when a user made just now did not exist yet.
                conn.execute("SET TRANSACTION AS OF SYSTEM TIME '-3s'")
                ((total, user),) = conn.execute("SELECT sum(amount), session_user FROM drill")
            what, detail = ("ok", user) if total == 200 * 100 else ("error", f"the sum is {total}")
        except (psycopg.Error, PoolTimeout) as error:
            what, detail = "error", f"{type(error).__name__} {str(error).splitlines()[0]}"
        # In one write: print() makes two, and threads without a GIL mix them up.
        sys.stdout.write(f"{began:.3f} {what} {(time.time() - began) * 1000:.1f} {detail}\n")
        sys.stdout.flush()


threads = [threading.Thread(target=work) for _ in range(3)]
for thread in threads:
    thread.start()
stop.wait()
for thread in threads:
    thread.join()
pool.close()
