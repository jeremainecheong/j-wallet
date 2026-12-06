"""Scripted faults on API calls: the cases the real sandbox cannot produce on demand.

A rule matches by method and path prefix, fires ``count`` times (``None`` means forever) with the given
probability, and applies one action:

- ``commit_then_drop``: the request takes effect, then the connection closes with no response.
  This is the lost-response case that idempotency keys exist for.
- ``fail_before_commit``: answer ``status`` (500, 429, 409 ...) without doing anything.
- ``drop_before_commit``: close the connection without doing anything.
- ``delay``: wait ``delay_ms``, then handle the request normally.
"""

import itertools
import random
import threading
from dataclasses import asdict, dataclass

ACTIONS = {"commit_then_drop", "fail_before_commit", "drop_before_commit", "delay"}
ALIASES = {"drop_after_commit": "commit_then_drop", "error": "fail_before_commit"}


@dataclass
class FaultRule:
    id: str
    action: str
    method: str | None = None
    path_prefix: str = "/v1/"
    status: int = 500
    delay_ms: int = 0
    count: int | None = 1
    probability: float = 1.0
    fired: int = 0

    def describe(self) -> dict:
        d = asdict(self)
        d["match"] = {"method": d.pop("method"), "path_prefix": d.pop("path_prefix")}
        return d


class Faults:
    def __init__(self, seed: str) -> None:
        self.seed = seed
        self.rules: list[FaultRule] = []
        self.lock = threading.Lock()
        self._ids = itertools.count(1)
        self._rngs: dict[str, random.Random] = {}

    def add(self, spec: dict) -> FaultRule:
        action = ALIASES.get(spec.get("action", ""), spec.get("action"))
        if action not in ACTIONS:
            raise ValueError(f"action must be one of {sorted(ACTIONS)}")
        match = spec.get("match") or {}
        count = spec.get("count", 1)
        rule = FaultRule(
            id=f"flt_{next(self._ids)}",
            action=action,
            method=(match.get("method") or spec.get("method") or None),
            path_prefix=match.get("path_prefix") or spec.get("path_prefix") or "/v1/",
            status=int(spec.get("status", 500)),
            delay_ms=int(spec.get("delay_ms", 0)),
            count=None if count is None else int(count),
            probability=float(spec.get("probability", 1.0)),
        )
        with self.lock:
            self.rules.append(rule)
            self._rngs[rule.id] = random.Random(f"{self.seed}:{rule.id}")
        return rule

    def remove(self, rule_id: str | None = None) -> int:
        with self.lock:
            before = len(self.rules)
            self.rules = [r for r in self.rules if rule_id is not None and r.id != rule_id]
            return before - len(self.rules)

    def describe(self) -> list[dict]:
        with self.lock:
            return [r.describe() for r in self.rules]

    def pick(self, method: str, path: str) -> FaultRule | None:
        """The first matching rule that fires for this request, if any."""
        with self.lock:
            for rule in self.rules:
                if rule.count is not None and rule.fired >= rule.count:
                    continue
                if rule.method and rule.method.upper() != method:
                    continue
                if not path.startswith(rule.path_prefix):
                    continue
                if rule.probability < 1.0 and self._rngs[rule.id].random() >= rule.probability:
                    continue
                rule.fired += 1
                return rule
        return None
