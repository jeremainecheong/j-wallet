"""jwallet-engine serve | simulate | verify | copy | repair | mirror | drill | bench"""

import argparse
import logging
import sys


def main() -> None:
    parser = argparse.ArgumentParser(prog="jwallet-engine", description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)

    serve = commands.add_parser("serve", help="run the engine")
    serve.add_argument("folder")
    serve.add_argument("--host", default="127.0.0.1")
    serve.add_argument("--port", type=int, default=7070)
    serve.add_argument("--networks", type=int, default=2, help="threads that read and write connections")
    serve.add_argument("--segment", type=int, default=64, help="size of one file of the log, in MB")
    serve.add_argument("--snapshot-every", type=int, default=8, help="files of the log between two snapshots")
    serve.add_argument("--alone", action="store_true", help="confirm without a copy on a second machine")
    serve.add_argument("--new-copy", action="store_true", help="once, when another copy takes the place of the old one")

    simulate = commands.add_parser("simulate", help="try to break it, in worlds made of a seed")
    simulate.add_argument("--seed", type=int, default=1)
    simulate.add_argument("--story", action="store_true", help="tell what happens in this one world")
    simulate.add_argument("--worlds", type=int, help="this many, from the seed on")
    simulate.add_argument("--minutes", type=float, help="as many as there is time for")
    simulate.add_argument("--mistakes", action="store_true", help="put known mistakes in, and see whether it notices")

    verify = commands.add_parser("verify", help="read the whole log of a stopped engine and check every record")
    verify.add_argument("folder")
    verify.add_argument("--segment", type=int, default=64)

    snapshot = commands.add_parser("snapshot", help="save the books, so that a start is quicker; the engine does this")
    snapshot.add_argument("folder")
    snapshot.add_argument("--before", type=int, required=True, help="up to this file of the log")
    snapshot.add_argument("--segment", type=int, default=64)

    copy = commands.add_parser("copy", help="keep a copy of a running engine's log; it confirms nothing without")
    copy.add_argument("folder")
    copy.add_argument("--host", default="127.0.0.1")
    copy.add_argument("--port", type=int, default=7070)
    copy.add_argument("--segment", type=int, default=64)

    repair = commands.add_parser("repair", help="bring damaged records of a stopped engine back from a copy")
    repair.add_argument("folder")
    repair.add_argument("copy")
    repair.add_argument("--segment", type=int, default=64)

    mirror = commands.add_parser(
        "mirror", help="follow the real ledger with a running engine, and compare every balance"
    )
    mirror.add_argument("state", help="a file that remembers how far it got")
    mirror.add_argument("--host", default="127.0.0.1")
    mirror.add_argument("--port", type=int, default=7070)
    mirror.add_argument("--seconds", type=float, help="stop after this long; it never stops by itself otherwise")

    drill = commands.add_parser("drill", help="kill the real program again and again while people move money")
    drill.add_argument("--seconds", type=float, default=30)
    drill.add_argument("--clients", type=int, default=16)
    drill.add_argument("--seed", type=int, default=1)

    bench = commands.add_parser("bench", help="how many payments a running engine takes")
    bench.add_argument("--host", default="127.0.0.1")
    bench.add_argument("--port", type=int, default=7070)
    bench.add_argument("--connections", type=int, default=300)
    bench.add_argument("--each", type=int, default=1, help="payments in one request")
    bench.add_argument("--seconds", type=float, default=10)
    bench.add_argument("--processes", type=int, default=2)
    bench.add_argument("--times", help="a file for how many were confirmed after each 20 ms")

    options = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    sys.exit(globals()[f"_{options.command}"](options))


def _serve(options) -> None:
    from .disk import Folder
    from .log import Sizes
    from .server import Server

    sizes = Sizes(segment=options.segment << 20)
    Server(
        Folder(options.folder),
        sizes,
        options.host,
        options.port,
        options.networks,
        options.snapshot_every,
        options.alone,
        options.new_copy,
    ).run()


def _simulate(options) -> int:
    from .simulator import run

    if options.mistakes:
        return run.prove_it_notices()
    if options.worlds or options.minutes:
        return run.search(options.seed, options.worlds, options.minutes and options.minutes * 60)
    return run.tell(options.seed, options.story)


def _snapshot(options) -> int:
    import os

    from . import snapshot
    from .disk import Folder, InUse
    from .log import Damaged, Sizes

    os.nice(10)  # people paying come first
    folder = Folder(options.folder)
    try:
        folder.lock("snapshot.lock")
        logging.info("saved %s", snapshot.advance(folder, Sizes(segment=options.segment << 20), options.before))
    except InUse:
        return 0
    except Damaged as error:
        # The engine's balances are right, and it goes on. But the file is needed for the next start.
        logging.critical("the log is damaged, bring it back from a copy (jwallet-engine repair): %s", error)
        return 1


def _copy(options) -> None:
    import os

    from .client import Client
    from .copy import Copier, follow
    from .disk import Folder
    from .log import Sizes

    folder = Folder(options.folder)
    folder.lock()
    copier = Copier(folder, Sizes(segment=options.segment << 20), os.urandom(16))
    follow(copier, Client(options.host, options.port, patience=5))


def _repair(options) -> None:
    from .copy import repair
    from .disk import Folder
    from .log import Sizes

    folder = Folder(options.folder)
    folder.lock()
    mended = repair(folder, Folder(options.copy), Sizes(segment=options.segment << 20))
    print(f"{len(mended)} records brought back: {mended[:20]}")


def _mirror(options) -> int:
    import os
    import time
    from pathlib import Path

    import psycopg

    from .client import Client
    from .mirror import Different, Mirror

    client = Client(options.host, options.port, patience=60)
    while True:
        try:
            Mirror(os.environ["RECON_DATABASE_URL"], client, Path(options.state)).run(options.seconds)
            return 0
        except Different as error:
            logging.critical("the books differ: %s", error)
            return 1
        except psycopg.Error as error:  # the database went away; go on where we were when it is back
            logging.warning("lost the database, trying again: %s", error)
            time.sleep(5)


def _drill(options) -> None:
    import tempfile
    from pathlib import Path

    from .drill import drill

    # Not /tmp: that is often memory.
    with tempfile.TemporaryDirectory(prefix="engine-drill-", dir=Path.home()) as folder:
        drill(Path(folder), options.seconds, options.clients, options.seed)


def _bench(options) -> None:
    from .bench import bench

    address = options.host, options.port
    bench(address, options.connections, options.each, options.seconds, options.processes, options.times)


def _verify(options) -> int:
    from .disk import Folder
    from .log import Sizes
    from .verify import verify

    return verify(Folder(options.folder), Sizes(segment=options.segment << 20))


if __name__ == "__main__":
    main()
