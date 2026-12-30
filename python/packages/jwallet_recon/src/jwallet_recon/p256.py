"""Checks ECDSA signatures on P-256 with SHA-256, in plain Python.

Only checking, never signing, so nothing here is secret and timing does not
matter. It saves the checks of the books a compiled dependency, and
web/public/check-receipt.py carries the same lines for people who trust neither.
"""

from hashlib import sha256

P = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
G = (
    0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296,
    0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5,
)
# What comes before the point in the DER of a P-256 public key.
KEY_PREFIX = bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107034200 04")

type Point = tuple[int, int] | None


def _add(a: Point, b: Point) -> Point:
    if a is None or b is None:
        return a or b
    if a[0] == b[0]:
        if (a[1] + b[1]) % P == 0:
            return None
        slope = (3 * a[0] * a[0] - 3) * pow(2 * a[1], -1, P)
    else:
        slope = (b[1] - a[1]) * pow(b[0] - a[0], -1, P)
    x = (slope * slope - a[0] - b[0]) % P
    return x, (slope * (a[0] - x) - a[1]) % P


def _sum_of_products(u: int, a: Point, v: int, b: Point) -> Point:
    both, total = _add(a, b), None
    for bit in range(max(u.bit_length(), v.bit_length()) - 1, -1, -1):
        total = _add(total, total)
        chosen = {(1, 0): a, (0, 1): b, (1, 1): both}.get((u >> bit & 1, v >> bit & 1))
        total = _add(total, chosen)
    return total


def _integers(der: bytes) -> tuple[int, int]:
    """The two numbers of a DER signature: SEQUENCE { INTEGER r, INTEGER s }."""
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2 or der[2] != 2:
        raise ValueError("not an ECDSA signature")
    end = 4 + der[3]
    if end + 2 > len(der) or der[end] != 2 or end + 2 + der[end + 1] != len(der):
        raise ValueError("not an ECDSA signature")
    return int.from_bytes(der[4:end]), int.from_bytes(der[end + 2 :])


def verify(public_der: bytes, signature_der: bytes, message: bytes) -> bool:
    """Did the holder of this key (SubjectPublicKeyInfo, DER) sign this message?"""
    if len(public_der) != 91 or not public_der.startswith(KEY_PREFIX):
        return False
    key = int.from_bytes(public_der[27:59]), int.from_bytes(public_der[59:])
    if max(key) >= P or (key[1] ** 2 - key[0] ** 3 + 3 * key[0] - B) % P:
        return False
    try:
        r, s = _integers(signature_der)
    except ValueError:
        return False
    if not (0 < r < N and 0 < s < N):
        return False
    inverse = pow(s, -1, N)
    digest = int.from_bytes(sha256(message).digest())
    point = _sum_of_products(digest * inverse % N, G, r * inverse % N, key)
    return point is not None and point[0] % N == r
