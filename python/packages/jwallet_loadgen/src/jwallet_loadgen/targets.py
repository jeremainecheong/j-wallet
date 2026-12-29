"""Compares measured journeys with the speed limits kept in the repository."""

import json
from pathlib import Path

LIMITS = ("p50_ms", "p99_ms", "per_s")


def load(path: Path, journeys: set[str]) -> dict[str, dict[str, float]]:
    """Reads limits by journey, refusing a file that would check nothing or misspells a name."""
    targets = {name: limits for name, limits in json.loads(path.read_text()).items() if name != "about"}
    if unknown := targets.keys() - journeys:
        raise ValueError(f"{path}: unknown journeys {sorted(unknown)}")
    if not targets:
        raise ValueError(f"{path}: no journeys")
    for name, limits in targets.items():
        if not limits or limits.keys() - set(LIMITS):
            raise ValueError(f"{path}: {name} takes some of {', '.join(LIMITS)}")
    return targets


def misses(row: dict, limits: dict[str, float]) -> list[str]:
    """What this journey failed, in words. Empty means it passed."""
    name = row["journey"]
    if row["status"] == "VOID":
        return [f"{name} broke the ledger: {'; '.join(row['problems'][:3])}"]
    found = [f"{name}: {row['failed']} requests failed"] if row["failed"] else []
    if not row["requests"]:
        return [*found, f"{name}: nothing succeeded"]
    for limit, wanted in limits.items():
        if limit == "per_s":
            if row["per_s"] < wanted:
                found.append(f"{name}: {row['per_s']} per second, wanted at least {wanted}")
        elif (got := row["latency_ms"][limit.removesuffix("_ms")]) > wanted:
            found.append(f"{name}: {limit.removesuffix('_ms')} {got} ms, wanted at most {wanted} ms")
    return found
