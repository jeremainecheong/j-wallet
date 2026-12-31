"""Kills the fraud patterns' Flink job, and Kafka under it, while payments run.

    make fraud-drill

Honest traffic and planted thieves go into a Kafka of our own for a minute,
shuffled a little, some of it twice, with a few messages that make no sense.
Meanwhile the worker, the job manager and Kafka are killed without warning,
one after the other. At the end Flink must have found exactly what the same
patterns find when plain Python reads every message once, in order: nothing
missed, and nobody else accused.
"""

import argparse
import json
import subprocess
import sys
import threading
import time
from pathlib import Path

from confluent_kafka import Consumer, Producer

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "python/fraud_watch/tests"))

from fraud_watch.checks import parse  # noqa: E402
from fraud_watch.patterns import run  # noqa: E402
from world import MINUTE, SECOND, World  # noqa: E402

COMPOSE = ["docker", "compose", "-f", str(ROOT / "test/fraud_watch/docker-compose.yml")]
BROKER = "localhost:19095"
CHECKS, FINDINGS = "jwallet.risk-checks.v1", "jwallet.risk-findings.v1"
NONSENSE = ["", "{", "[1,2]", '{"operation": "transfer"}', '{"id": 1, "operation": "transfer", "created_at": "soon"}']


def compose(*command: str) -> str:
    done = subprocess.run([*COMPOSE, *command], capture_output=True, text=True)
    if done.returncode:
        raise SystemExit(f"{' '.join(command)}: {done.stderr[-1500:]}")
    return done.stdout


def key(finding) -> tuple:
    return finding["pattern"], finding["kind"], finding["value"]


def invent(seconds: int, a_second: int, start: int) -> list[tuple[float, str]]:
    """[(second to send it, message)], thieves spread over the whole time, so that each crash falls into some."""
    world = World(int(start) % 1000, start)
    thieves = []
    for n in range(0, seconds - 10, 6):
        at = n * SECOND
        chain = [world.id() for _ in range(4)]
        for step in range(3):
            world.send(at + step * 3 * SECOND, chain[step], chain[step + 1], 300_00)
        network, collector = world.id(), world.id()
        for step in range(4):
            world.stolen(at + step * 2 * SECOND, world.id(), world.id(), address_key=network)
            world.topped_up(at + step * 2 * SECOND, world.id(), collector)
    for n in range(60):  # the wave
        world.card(n * SECOND * (seconds - 5) // 60, world.id(), declined=True)
    thieves, world.rows = world.rows, []
    people = [world.id() for _ in range(200_000)]
    shops = [world.id() for _ in range(40)]
    for n in range(seconds * a_second):
        at = n * SECOND // a_second
        if n % 5 == 0:
            world.card(at, world.random.choice(shops), world.random.random() < 0.1)
        else:
            world.send(at, world.random.choice(people), world.random.choice(people), world.random.randrange(500, 20000))
    world.rows += thieves
    dice, sent = world.random, []
    for row, message in zip(world.rows, world.messages(), strict=True):
        from_start = parse(message).at - start
        at = from_start / 1000 + (0.2 if row["outcome"] else 0)
        sent.append((at, message))
        if dice.random() < 0.1:  # again, up to five seconds later
            sent.append((at + dice.random() * 5, message))
    sent += [(dice.random() * seconds, message) for message in NONSENSE]
    # And one from a computer whose clock is a day ahead.
    ahead = World(9, start + 24 * 60 * MINUTE)
    ahead.send(0, "a", "b", 100_00)
    sent.append((seconds / 2, ahead.messages()[0]))
    return sorted(sent)


def produce(sent, began: float) -> None:
    # Kafka will be away for a while. A changefeed waits for it too.
    producer = Producer(
        {
            "bootstrap.servers": BROKER,
            "message.timeout.ms": 120_000,
            "enable.idempotence": True,
            "linger.ms": 5,
            "log_level": 0,
        }
    )
    for at, message in sent:
        wait = began + at - time.time()
        if wait > 0:
            producer.poll(0)
            time.sleep(wait)
        id = message[message.find('"id": "') + 7 :][:36] if '"id": "' in message else None
        producer.produce(CHECKS, message, key=id)
    if left := producer.flush(120):
        raise SystemExit(f"{left} messages never reached Kafka")


def crash(service: str, away: float) -> None:
    compose("kill", "-s", "KILL", service)
    time.sleep(away)
    compose("start", service)


def job_state() -> str:
    page = "curl -fs http://localhost:8081/jobs/overview"
    done = subprocess.run([*COMPOSE, "exec", "-T", "fraud-watch", "sh", "-c", page], capture_output=True, text=True)
    jobs = json.loads(done.stdout)["jobs"] if done.returncode == 0 and done.stdout else []
    tasks = jobs[0]["tasks"] if jobs else {}
    return "RUNNING" if tasks and tasks["running"] == tasks["total"] else "starting"


def wait_until(what: str, true, seconds: int) -> float:
    began = time.time()
    while not true():
        if time.time() - began > seconds:
            return -1
        time.sleep(0.5)
    print(f"  {what} after {time.time() - began:.1f} s", flush=True)
    return time.time() - began


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("--seconds", type=int, default=60)
    options.add_argument("--rate", type=int, default=200, help="honest checks a second")
    options.add_argument("--calm", action="store_true", help="kill nothing: how fast is it on a good day?")
    options.add_argument("--keep", action="store_true", help="leave it running afterwards")
    given = options.parse_args()

    compose("down", "-v", "--remove-orphans")
    compose("up", "-d", "--wait", "kafka")
    for topic in (CHECKS, FINDINGS):
        compose(
            "exec",
            "-T",
            "kafka",
            "/opt/kafka/bin/kafka-topics.sh",
            "--bootstrap-server",
            "kafka:19092",
            "--create",
            "--topic",
            topic,
        )
    compose("up", "-d", "--no-build", "fraud-watch", "fraud-watch-worker")
    try:
        if wait_until("every part of the job runs", lambda: job_state() == "RUNNING", 90) < 0:
            raise SystemExit("the job did not start")
        return drill(given)
    finally:
        if not given.keep:
            compose("down", "-v", "-t", "2")


def drill(given) -> int:
    began = time.time() + 5  # inventing takes a moment
    sent = invent(given.seconds, given.rate, round(began * 1000))
    readable, seen = [], set()
    for _, message in sent:
        try:
            check = parse(message, began * 1000 + given.seconds * 1000)
        except ValueError:
            continue
        if (check.id, check.outcome) not in seen:
            seen.add((check.id, check.outcome))
            readable.append(check)
    expected = {(finding.pattern, finding.kind, finding.value) for finding in run(readable)}
    print(f"  {len(sent)} messages for {given.seconds} s, {len(expected)} things to find", flush=True)

    consumer = Consumer(
        {"bootstrap.servers": BROKER, "group.id": "drill", "auto.offset.reset": "earliest", "log_level": 0}
    )
    consumer.subscribe([FINDINGS])
    sender = threading.Thread(target=produce, args=(sent, began))
    sender.start()
    crashes = [] if given.calm else [(10, "fraud-watch-worker", 2), (25, "fraud-watch", 2), (42, "kafka", 5)]
    found, delays = {}, []

    def listen():
        message = consumer.poll(0.1)
        while message:
            if not message.error():
                finding = json.loads(message.value())
                if key(finding) not in found:
                    delays.append(time.time() - finding["seen_at"] / 1000)
                found[key(finding)] = found.get(key(finding), 0) + 1
            message = consumer.poll(0)

    breaking = []
    while sender.is_alive():
        while crashes and time.time() > began + crashes[0][0]:
            _, service, away = crashes.pop(0)
            print(f"  {time.time() - began:.0f} s: killing {service}", flush=True)
            breaking.append(threading.Thread(target=crash, args=(service, away)))
            breaking[-1].start()
        listen()
    for thread in breaking:
        thread.join()
    quiet = time.time()
    while time.time() - quiet < 60 and not expected <= found.keys():
        listen()
    print(
        f"  all found {time.time() - quiet:.1f} s after the last message"
        if expected <= found.keys()
        else "  gave up waiting"
    )
    settled = time.time()
    while time.time() - settled < 5:  # anything that should not be there?
        listen()
    consumer.close()

    missed, wrong = expected - found.keys(), found.keys() - expected
    delays.sort()
    print(
        f"  found {len(found)} of {len(expected)}, {sum(found.values())} messages. "
        f"Missed {len(missed)}, wrong {len(wrong)}"
    )
    half, most = delays[len(delays) // 2], delays[-1]
    print(f"  from the last check of a pattern to its finding: {half:.2f} s in half of them, {most:.1f} s at most")
    for name, things in (("missed", missed), ("wrong", wrong)):
        for thing in sorted(things)[:5]:
            print(f"  {name}: {thing}")
    return 1 if missed or wrong else 0


if __name__ == "__main__":
    sys.exit(main())
