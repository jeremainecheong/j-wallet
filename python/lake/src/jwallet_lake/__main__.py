"""jwallet-lake: loads the data lake, looks after it and asks it things. `jwallet-lake --help` lists what it can do."""

import argparse
import json
import logging
import os
import sys
from datetime import date, datetime

from . import asks, engine, follow, replay
from .audit import compare
from .feeds import Feeds
from .landing import Landing
from .load import load
from .settings import Settings
from .store import Store
from .tidy import tidy


def arguments() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="jwallet-lake", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p_follow = sub.add_parser("follow", help="keep loading, tidy up and compare with the database once a day (the service)")
    p_follow.add_argument(
        "--every", type=float, default=float(os.environ.get("LAKE_LOAD_EVERY") or 300), help="seconds between loads"
    )
    sub.add_parser("load", help="bring in everything that is new, once")
    sub.add_parser("check", help="compare every row of the lake with the database, as of the same moment")
    sub.add_parser("tidy", help="make large files of small ones, and delete files nobody needs any more")
    p_books = sub.add_parser("books", help="what every kind of account held at the end of a day")
    p_books.add_argument("--on", type=date.fromisoformat, required=True, metavar="YYYY-MM-DD")
    sub.add_parser("regulars", help="month by month, how many new customers came back")
    p_sql = sub.add_parser(
        "sql", help="ask anything: tables accounts, journals, lines, events, orders, payments, refunds, shops, wallets"
    )
    p_sql.add_argument("query")
    p_sql.add_argument("--rows", type=int, default=50)
    p_replay = sub.add_parser("replay", help="send past events through Kafka again, to a topic of their own")
    p_replay.add_argument("--from", dest="start", type=datetime.fromisoformat, required=True)
    p_replay.add_argument("--to", dest="end", type=datetime.fromisoformat, required=True)
    p_replay.add_argument("--type", action="append", default=[], help="only this event_type; repeatable")
    p_replay.add_argument("--topic", required=True, help="a new name, such as replay.jwallet.payments.v1")
    p_replay.add_argument("--brokers", default=os.environ.get("KAFKA_BROKERS") or "localhost:9092")
    sub.add_parser("start-over", help="throw the lake away and read everything again, after the database was restored")
    sub.add_parser("stop", help="end the changefeeds, when the lake is switched off for good")
    return parser


def main() -> None:
    args = arguments().parse_args()
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "INFO"), format="%(asctime)s %(levelname)s %(name)s %(message)s")
    logging.getLogger("py4j").setLevel("WARNING")
    settings = Settings()
    store, landing = Store(settings.database), Landing(settings)
    feeds = Feeds(settings, landing)
    if args.command == "stop":
        with store.connect() as conn:
            feeds.stop(conn)
        return
    if args.command == "start-over":
        store.start_over()
        print("the next load begins again")
        return
    spark = engine.start(settings)
    match args.command:
        case "follow":
            follow.follow(spark, store, feeds, landing, args.every, settings.keep_old_files_days)
        case "load":
            done = load(spark, store, feeds, landing)
            print(json.dumps(done.report()) if done else "nothing new")
        case "tidy":
            print(json.dumps(tidy(spark, store, settings.keep_old_files_days)))
        case _:
            ask(spark, store, args)


def ask(spark, store: Store, args: argparse.Namespace) -> None:
    cut = store.newest()
    if cut is None:
        sys.exit("the lake is empty; run `jwallet-lake load` first")
    engine.open_views(spark, cut)
    match args.command:
        case "check":
            rows, differences = compare(spark, store, cut)
            print(json.dumps({"rows": rows, "differences": differences}))
            sys.exit(1 if differences else 0)
        case "books":
            asks.books_on(spark, args.on).show(1000, truncate=False)
        case "regulars":
            asks.regulars(spark).show(1000, truncate=False)
        case "sql":
            spark.sql(args.query).show(args.rows, truncate=False)
        case "replay":
            sent = replay.send(replay.past(spark, args.start, args.end, args.type), args.brokers, args.topic)
            print(f"sent {sent} events to {args.topic}")


if __name__ == "__main__":
    main()
