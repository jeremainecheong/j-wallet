"""The Prometheus text format, just the part this exporter needs."""

from collections.abc import Iterable
from dataclasses import dataclass, field


@dataclass(frozen=True)
class Sample:
    name: str
    value: float
    labels: dict[str, str] = field(default_factory=dict)


def _escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("\n", "\\n").replace('"', '\\"')


def render(samples: Iterable[Sample], help_texts: dict[str, str]) -> str:
    by_name: dict[str, list[Sample]] = {}
    for sample in samples:
        by_name.setdefault(sample.name, []).append(sample)
    lines = []
    for name, group in sorted(by_name.items()):
        lines += [f"# HELP {name} {help_texts[name]}", f"# TYPE {name} gauge"]
        for sample in group:
            labels = ",".join(f'{key}="{_escape(str(value))}"' for key, value in sample.labels.items())
            # repr keeps integers exact; amounts can be larger than %g shows.
            lines.append(f"{name}{{{labels}}} {sample.value!r}" if labels else f"{name} {sample.value!r}")
    return "\n".join(lines) + "\n"
