"""Runs worlds: one, to read its story, or as many as there is time for."""

import os
import time
import traceback
from collections import Counter
from concurrent.futures import ProcessPoolExecutor, as_completed
from itertools import repeat

from .judge import Wrong
from .mistakes import MISTAKES
from .world import World

CHUNK = 100


def one(seed: int, story: list[str] | None = None) -> tuple[str | None, World]:
    """Returns what went wrong, or None."""
    world = World(seed, story)
    try:
        world.run()
    except Wrong as error:
        return str(error), world
    except Exception:  # the engine fell over: just as bad
        return traceback.format_exc(), world
    return None, world


def many(seeds: range) -> tuple[list[tuple[int, str]], Counter]:
    failures, counts = [], Counter()
    for seed in seeds:
        error, world = one(seed)
        counts += world.counts
        if error:
            failures.append((seed, error))
    counts["worlds"] = len(seeds)
    return failures, counts


def search(first: int, count: int | None, seconds: float | None, processes: int | None = None) -> int:
    """Runs worlds until enough of them, or enough time, have passed. Returns how many failed."""
    began = time.monotonic()
    totals: Counter = Counter()
    failed: list[tuple[int, str]] = []
    seed = first
    said = began
    with ProcessPoolExecutor(processes or os.cpu_count()) as pool:
        running = set()
        while True:
            while len(running) < 2 * pool._max_workers and (count is None or seed < first + count):
                if seconds and time.monotonic() - began > seconds:
                    break
                end = seed + CHUNK if count is None else min(seed + CHUNK, first + count)
                running.add(pool.submit(many, range(seed, end)))
                seed = end
            if not running:
                break
            done = next(as_completed(running))
            running.discard(done)
            failures, counts = done.result()
            totals += counts
            failed += failures
            for number, error in failures[:3]:
                print(f"seed {number}: {error}", flush=True)
            if time.monotonic() - said > 60:
                said = time.monotonic()
                print(f"{totals['worlds']:,} worlds, {len(failed)} went wrong", flush=True)
            if len(failed) >= 20:
                break
    spent = time.monotonic() - began
    print(f"\n{totals.pop('worlds'):,} worlds in {spent:.0f} s, seeds {first} to {seed - 1}. {len(failed)} went wrong.")
    for name, number in totals.most_common():
        print(f"  {number:>15,}  {name}")
    if failed:
        print(f"\nRead one of them: jwallet-engine simulate --seed {failed[0][0]} --story")
    return len(failed)


def tell(seed: int, story: bool) -> int:
    lines: list[str] | None = [] if story else None
    error, world = one(seed, lines)
    if lines:
        print("\n".join(lines))
    print(f"seed {seed}: {error or 'nothing went wrong'} (trace {world.trace:08x})")
    return 1 if error else 0


def prove_it_notices(most: int = 10_000) -> int:
    """Puts each known mistake into the engine and counts how many worlds it takes to notice."""
    missed = 0
    with ProcessPoolExecutor() as pool:
        for mistake, (worlds, error) in zip(
            MISTAKES, pool.map(_notice, range(len(MISTAKES)), repeat(most)), strict=True
        ):
            missed += error is None
            found = f"noticed in world {worlds:,}" if error else f"MISSED in {worlds:,} worlds"
            print(f"{found:<24}  {mistake.name}", flush=True)
            if error:
                last = error.strip().splitlines()[-1]
                print(f"{'':<24}  {last if len(last) < 200 else last[:200] + '...'}")
    print(f"\n{len(MISTAKES) - missed} of {len(MISTAKES)} mistakes noticed")
    return missed


def _notice(number: int, most: int) -> tuple[int, str | None]:
    with MISTAKES[number].made():
        for seed in range(1, most + 1):
            error, _ = one(seed)
            if error:
                return seed, error
    return most, None
