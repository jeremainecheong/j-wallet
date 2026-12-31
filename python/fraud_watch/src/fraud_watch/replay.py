"""The patterns without Flink, for trying them on history: a check a line in, what it made us find a line out.

    ruby/core/bin/risk-replay --watch

runs this beside core's rules, so that both see the same past in the same order.
"""

import json
import sys

from .checks import parse
from .patterns import Memory


def main() -> None:
    memory = Memory()
    for line in sys.stdin:
        check = parse(line)
        findings = [finding._asdict() for finding in memory.add(check)] if check else []
        print(json.dumps(findings), flush=True)


if __name__ == "__main__":
    main()
