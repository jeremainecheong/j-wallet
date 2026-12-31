#!/usr/bin/env python3
"""How often would the canary rules be wrong? Plays thousands of releases with dice.

    uv run --with numpy test/recovery/canary_odds.py [releases]

Uses the numbers in observability/prometheus/rules/releases.yml: every 15 seconds each operation's
share of bad calls on the new version is compared with the old one's. In every look the old version
counts as much as the new one, and older looks count less. It has to be worse twice in a row.
The mix below is what an everyday shop day looks like: a few busy operations and many rare ones,
where the busiest are refused about one time in ten.
"""

import sys

import numpy as np

SEED, LOOK_S, KEEP = 7, 15, 0.9755  # what is left of a call at the next look
Z, FEWEST_BAD, FEWEST_OLD = 5, 5, 20
MARGIN = {"failed": 0.01, "refused": 0.05, "slow": 0.10}
STEPS = [(0.05, 10), (0.25, 10), (0.50, 10)]  # weight, looks: a step passes after 2.5 minutes at the earliest
SHARE = np.array([0.3, 0.2, 0.15, 0.1] + [0.25 / 26] * 26)  # of all calls, for each of 30 operations
NORMAL = {"failed": np.full(30, 0.002), "refused": np.where(np.arange(30) < 4, 0.10, 0.03), "slow": np.full(30, 0.05)}


def play(rng, releases, per_second, changed=None, outage=None):
    """For each release: seconds until it was stopped (inf = never), and calls the new version had answered by then.

    outage=(looks, chance): both versions fail this often, from a random look on.
    """
    weights = np.concatenate([np.full(looks, weight) for weight, looks in STEPS])
    looks, calls = len(weights), per_second * LOOK_S * SHARE
    share = weights[:, None, None]
    old, new = (rng.poisson(calls * part, (looks, releases, 30)) for part in (1 - share, share))
    down = np.zeros((looks, releases, 1))
    if outage:
        starts = rng.integers(0, looks - 2, releases)
        for look in range(outage[0]):
            down[np.minimum(starts + look, looks - 1), np.arange(releases)] = outage[1]
    # What a call of the old version counts, so that both weigh the same in every look.
    worth = np.minimum(new.sum(2) / np.maximum(old.sum(2), 1), 1)[:, :, None]
    stopped = np.full(releases, np.inf)
    for kind, margin in MARGIN.items():
        chance = NORMAL[kind] + (1 - NORMAL[kind]) * down if kind == "failed" else NORMAL[kind]
        worse = np.clip(chance + changed[kind], 0, 1) if changed and kind in changed else chance
        old_bad, new_bad = rng.binomial(old, chance), rng.binomial(new, worse)
        before_that = np.zeros((releases, 31), dtype=bool)
        n0 = n1 = b0 = b1 = q0 = q1 = 0.0
        for look in range(looks):
            w = worth[look]
            n0, b0, q0 = n0 * KEEP + old[look] * w, b0 * KEEP + old_bad[look] * w, q0 * KEEP**2 + old[look] * w**2
            n1, b1, q1 = n1 * KEEP + new[look], b1 * KEEP + new_bad[look], q1 * KEEP**2 + new[look]
            # The same for all operations together, as the rule does.
            N0, N1, B0, B1, Q0, Q1 = (np.concatenate([x, x.sum(1, keepdims=True)], 1) for x in (n0, n1, b0, b1, q0, q1))
            with np.errstate(divide="ignore", invalid="ignore"):
                share0, share1, e0, e1 = B0 / N0, B1 / N1, N0**2 / Q0, N1**2 / Q1
                angle = [np.arcsin(np.sqrt((x * e + 3 / 8) / (e + 3 / 4))) for x, e in ((share1, e1), (share0, e0))]
                z = 2 * (angle[0] - angle[1]) / np.sqrt(1 / e0 + 1 / e1)
                suspicion = (share1 - share0 > margin) & (z > Z) & (B1 >= FEWEST_BAD) & (e0 >= FEWEST_OLD)
            stop, before_that = (suspicion & before_that).any(1), suspicion
            stopped = np.where(stop, np.minimum(stopped, (look + 1) * LOOK_S), stopped)
    seen = np.minimum(stopped, looks * LOOK_S) / LOOK_S
    answered = np.array([new[: int(n), i].sum() for i, n in enumerate(seen)])
    return stopped, answered


def only(operation, amount):
    return np.where(np.arange(30) == operation, amount, 0.0)


def main():
    releases = int(sys.argv[1]) if len(sys.argv) > 1 else 2000
    rng = np.random.default_rng(SEED)
    cases = [
        ("nothing wrong", None),
        ("nothing wrong, an outage for both: 15 s, half", None, (1, 0.5)),
        ("nothing wrong, an outage for both: 2 min, all", None, (8, 1.0)),
        ("2 in 100 calls fail", {"failed": 0.02}),
        ("every call fails", {"failed": 1.0}),
        ("the busiest operation refuses 1 more in 4", {"refused": only(0, 0.25)}),
        ("one rare operation (1% of calls) always fails", {"failed": only(20, 1.0)}),
        ("1 in 4 calls has become slow", {"slow": 0.25}),
    ]
    print(f"{releases} releases each, seed {SEED}")
    print(f"{'the new version':<47}{'calls/s':>8}{'stopped':>10}{'after (median)':>16}{'calls it had answered':>23}")
    for name, changed, *outage in cases:
        for per_second in (30, 300):
            stopped, answered = play(rng, releases, per_second, changed, *outage)
            hit = np.isfinite(stopped)
            when = f"{np.median(stopped[hit]):.0f} s" if hit.any() else "-"
            share = f"{np.median(answered[hit] / (per_second * stopped[hit])):.1%} of all" if hit.any() else "-"
            print(f"{name:<47}{per_second:>8}{hit.mean():>10.2%}{when:>16}{share:>23}")


if __name__ == "__main__":
    main()
