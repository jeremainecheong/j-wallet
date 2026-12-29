"""Checking the webhooks J-Wallet sends you. Needs no API key."""

from __future__ import annotations

import hashlib
import hmac
import json
import time
from collections.abc import Sequence
from typing import cast

from ._errors import SignatureVerificationError
from .types import Event

DEFAULT_TOLERANCE = 300


def construct_event(
    body: bytes | str,
    header: str | None,
    secret: str | Sequence[str],
    *,
    tolerance: int = DEFAULT_TOLERANCE,
    now: int | None = None,
) -> Event:
    """Checks that a webhook came from J-Wallet and returns its event.

    ``body`` must be the raw request body, exactly as it arrived: parsing and re-encoding the JSON breaks the
    signature. ``header`` is the JWallet-Signature header. Pass several secrets while you move from one endpoint to
    another.
    """
    secrets = [secret] if isinstance(secret, str) else list(secret)
    if not secrets or not all(secrets):
        raise SignatureVerificationError("No webhook secret given")
    raw = body.encode() if isinstance(body, str) else body
    timestamp, signatures = _parse(header)
    if abs((int(time.time()) if now is None else now) - int(timestamp)) > tolerance:
        raise SignatureVerificationError("The signature is too old")

    expected = [_sign(raw, candidate, timestamp).encode() for candidate in secrets]
    if not any(hmac.compare_digest(given.encode(), wanted) for given in signatures for wanted in expected):
        raise SignatureVerificationError("The signature does not match the body")
    try:
        return cast(Event, json.loads(raw))
    except ValueError as error:
        raise SignatureVerificationError("The body is not JSON") from error


def generate_test_header(body: bytes | str, secret: str, timestamp: int | None = None) -> str:
    """Signs a body as J-Wallet would, so you can test your webhook handler."""
    at = str(int(time.time()) if timestamp is None else timestamp)
    return f"t={at},v1={_sign(body.encode() if isinstance(body, str) else body, secret, at)}"


def _sign(body: bytes, secret: str, timestamp: str) -> str:
    return hmac.new(secret.encode(), timestamp.encode() + b"." + body, hashlib.sha256).hexdigest()


def _parse(header: str | None) -> tuple[str, list[str]]:
    pairs = [part.strip().split("=", 1) for part in (header or "").split(",") if "=" in part]
    timestamp = next((value for key, value in pairs if key == "t"), "")
    signatures = [value for key, value in pairs if key == "v1"]
    if not (timestamp.isascii() and timestamp.isdecimal() and signatures):
        raise SignatureVerificationError("The JWallet-Signature header is missing or malformed")
    return timestamp, signatures
