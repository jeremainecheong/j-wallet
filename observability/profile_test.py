#!/usr/bin/env python3
"""profile.py's sums, on a small flame graph drawn by hand."""

import runpy
from pathlib import Path

add_up = runpy.run_path(str(Path(__file__).with_name("profile.py")))["add_up"]

# main 10 s, of which pay 7 s (1 s its own, check 4 s, check again inside it 2 s) and then list 2 s
SECOND = 1_000_000_000
NAMES = ["total", "main", "pay", "list", "check", "read"]
LEVELS = [
    [0, 10, 0, 0],
    [0, 10, 1, 1],
    [0, 7, 1, 2, 0, 2, 0, 3],
    [1, 6, 4, 4, 0, 1, 1, 5],
    [1, 2, 2, 4],
]
levels = [[v if i % 4 == 3 else v * SECOND for i, v in enumerate(level)] for level in LEVELS]

total, own, whole = add_up(NAMES, levels)
assert total == 10, total
assert own == {"main": 1, "pay": 1, "list": 0, "check": 6, "read": 1}, own
assert whole == {"main": 10, "pay": 7, "list": 2, "check": 6, "read": 1}, whole  # check calls itself, counted once

total, own, whole = add_up(NAMES, levels, under="pay")
assert (total, whole) == (7, {"pay": 7, "check": 6}), (total, whole)
print("ok")
