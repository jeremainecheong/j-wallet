"""Stripe's form encoding: ``a[b][c]=1``, ``a[]=x`` and ``a[0]=x`` into nested dicts and lists."""

import re
from urllib.parse import parse_qsl, urlencode

_KEY = re.compile(r"([^\[\]]+)|\[([^\[\]]*)\]")


def decode(body: str) -> dict:
    out: dict = {}
    for raw_key, value in parse_qsl(body, keep_blank_values=True):
        parts = [m.group(1) if m.group(1) is not None else m.group(2) for m in _KEY.finditer(raw_key)]
        if not parts:
            continue
        _insert(out, parts, value)
    return _listify(out)


def _insert(node: dict, parts: list[str], value: str) -> None:
    for i, part in enumerate(parts):
        last = i == len(parts) - 1
        if part == "":  # a[]=x appends
            part = str(sum(1 for k in node if k.isdigit()))
        if last:
            node[part] = value
        else:
            node = node.setdefault(part, {})
            if not isinstance(node, dict):
                raise ValueError(f"conflicting form keys at {part!r}")


def _listify(node):
    if not isinstance(node, dict):
        return node
    converted = {k: _listify(v) for k, v in node.items()}
    if converted and all(k.isdigit() for k in converted):
        return [converted[k] for k in sorted(converted, key=int)]
    return converted


def encode(params: dict) -> str:
    """Inverse of decode, for tests and the bundled client."""
    pairs: list[tuple[str, str]] = []

    def walk(prefix: str, value) -> None:
        if isinstance(value, dict):
            for k, v in value.items():
                walk(f"{prefix}[{k}]" if prefix else k, v)
        elif isinstance(value, list | tuple):
            for i, v in enumerate(value):
                walk(f"{prefix}[{i}]", v)
        elif isinstance(value, bool):
            pairs.append((prefix, "true" if value else "false"))
        elif value is not None:
            pairs.append((prefix, str(value)))

    walk("", params)
    return urlencode(pairs)
