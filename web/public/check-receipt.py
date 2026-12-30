#!/usr/bin/env python3
"""Checks a jwallet receipt, or watches the whole record, without trusting jwallet.

Needs Python 3.9 or later and nothing else, so you can read all of it first.

  python3 check-receipt.py receipt.json
      Is this payment in the record that jwallet signed, exactly as it says here?

  python3 check-receipt.py receipt.json https://the-jwallet-site
      The same, and does today's record still begin with the one on the receipt?

  python3 check-receipt.py https://the-jwallet-site
      Remembers the record in jwallet-seen.json and, each time it is run again, checks
      that it only grew since. Run it every hour and nobody can rewrite the past unseen.

Ends with 0 when all is well and 1 when it is not.

How it works: RFC 9162 (Certificate Transparency) for the hashes, c2sp.org/tlog-checkpoint for
the signed text, and docs/architecture/0023-the-books-are-sealed.md in jwallet's repository.
"""

import json
import os
import sys
import urllib.parse
import urllib.request
from base64 import b64decode
from datetime import datetime, timezone
from hashlib import sha256

SEEN = "jwallet-seen.json"


class Wrong(Exception):
    pass


# --- The signature: ECDSA on the curve P-256 -------------------------------------------------

P = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
G = (
    0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296,
    0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5,
)
KEY_PREFIX = bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d03010703420004")


def add(a, b):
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


def times(number, point):
    total = None
    while number:
        if number & 1:
            total = add(total, point)
        point = add(point, point)
        number >>= 1
    return total


def signed_by(key, signature, message):
    if len(key) != 91 or not key.startswith(KEY_PREFIX):
        return False
    point = int.from_bytes(key[27:59], "big"), int.from_bytes(key[59:], "big")
    if max(point) >= P or (point[1] ** 2 - point[0] ** 3 + 3 * point[0] - B) % P:
        return False
    if len(signature) < 8 or signature[0] != 0x30 or signature[1] != len(signature) - 2 or signature[2] != 2:
        return False
    end = 4 + signature[3]
    if end + 2 > len(signature) or signature[end] != 2 or end + 2 + signature[end + 1] != len(signature):
        return False
    r, s = int.from_bytes(signature[4:end], "big"), int.from_bytes(signature[end + 2 :], "big")
    if not (0 < r < N and 0 < s < N):
        return False
    inverse = pow(s, -1, N)
    digest = int.from_bytes(sha256(message).digest(), "big")
    found = add(times(digest * inverse % N, G), times(r * inverse % N, point))
    return found is not None and found[0] % N == r


# --- The tree of hashes ----------------------------------------------------------------------


def leaf(data):
    return sha256(b"\x00" + data).digest()


def pair(left, right):
    return sha256(b"\x01" + left + right).digest()


def climb(value, index, size, path):
    """RFC 9162, section 2.1.3.2: the root that an entry at this place and the hashes beside it lead to."""
    last = size - 1
    if not 0 <= index <= last:
        raise Wrong("the entry is said to be outside the record")
    for beside in path:
        if last == 0:
            raise Wrong("the way to the top is too long")
        if index & 1 or index == last:
            value = pair(beside, value)
            while not index & 1 and index:
                index, last = index >> 1, last >> 1
        else:
            value = pair(value, beside)
        index, last = index >> 1, last >> 1
    if last:
        raise Wrong("the way to the top is too short")
    return value


def only_grew(earlier, old_root, size, root, path):
    """RFC 9162, section 2.1.4.2: are the first entries of the later record exactly the earlier one?"""
    if earlier == size:
        return old_root == root
    path = list(path)
    if earlier & (earlier - 1) == 0:
        path.insert(0, old_root)
    if not path:
        return False
    index, last = earlier - 1, size - 1
    while index & 1:
        index, last = index >> 1, last >> 1
    before = after = path[0]
    for beside in path[1:]:
        if last == 0:
            return False
        if index & 1 or index == last:
            before, after = pair(beside, before), pair(beside, after)
            while not index & 1 and index:
                index, last = index >> 1, last >> 1
        else:
            after = pair(after, beside)
        index, last = index >> 1, last >> 1
    return last == 0 and before == old_root and after == root


# --- Receipts and checkpoints ----------------------------------------------------------------


def read_checkpoint(note, key):
    """(origin, size, root) of a checkpoint whose signature is good."""
    text, _, signature = note.partition("\n\n")
    lines = text.split("\n")
    if len(lines) != 3 or not signature.strip():
        raise Wrong("this is not a checkpoint")
    if not signed_by(b64decode(key), b64decode(signature.split()[-1])[4:], (text + "\n").encode()):
        raise Wrong("the signature on the record is not good")
    return lines[0], int(lines[1]), b64decode(lines[2])


def hash_of(part):
    return (
        b64decode(part["hash"]) if "hash" in part else sha256(b64decode(part["salt"]) + part["text"].encode()).digest()
    )


def check_receipt(receipt):
    if receipt.get("format") != "jwallet-receipt-v1" or not receipt.get("entries"):
        raise Wrong("this is not a receipt from jwallet")
    origin, size, root = read_checkpoint(receipt["checkpoint"], receipt["public_key"])
    print(f"Signed: record {origin} with {size:,} entries.")
    for entry in receipt["entries"]:
        value = leaf(b"".join(hash_of(part) for part in entry["parts"]))
        if climb(value, entry["index"], size, [b64decode(one) for one in entry["path"]]) != root:
            raise Wrong("this payment is not in the record as shown")
        print(f"In the record as entry {entry['index'] + 1:,}:")
        for part in entry["parts"]:
            print(f"  {describe(part)}")
    return {"origin": origin, "size": size, "checkpoint": receipt["checkpoint"], "public_key": receipt["public_key"]}


def describe(part):
    if "hash" in part:
        return "(a line for somebody else, hidden)"
    name, *fields = part["text"].rstrip("\n").split("\n")
    if name == "jwallet-journal-v1":
        when = datetime.fromtimestamp(int(fields[5]) / 1e6, timezone.utc)  # noqa: UP017
        return f"{when:%Y-%m-%d %H:%M:%S} UTC  {fields[1]}  {fields[3]}"
    return f"{int(fields[5]):+,} {fields[6]} (in cents)  {fields[2]}, {fields[4]}"


def get(site, path, **query):
    url = f"{site.rstrip('/')}{path}{'?' + urllib.parse.urlencode(query) if query else ''}"
    if not url.startswith(("https://", "http://localhost", "http://127.0.0.1")):
        raise Wrong("give an https address")
    with urllib.request.urlopen(url, timeout=30) as answer:  # noqa: S310
        return json.load(answer)


def check_growth(site, seen):
    """Compares what was seen before with what the site shows now. Returns the later of the two."""
    record = get(site, "/books/record")
    now = {name: record[name] for name in ("checkpoint", "public_key")}
    now["origin"], now["size"], root = read_checkpoint(**{"note": record["checkpoint"], "key": record["public_key"]})
    if not seen:
        print(f"First look: record {now['origin']} has {now['size']:,} entries. Remembered.")
        return now
    if seen["origin"] != now["origin"]:
        reason = next((one["reason"] for one in record["ended"] if one["origin"] == seen["origin"]), None)
        why = f"jwallet says why: {reason or 'nothing at all'}"
        raise Wrong(f"a new record was started. {why}. Remove {SEEN} to follow the new one")
    if seen["public_key"] != now["public_key"]:
        raise Wrong("the record is signed with another key than before")
    _, size, old_root = read_checkpoint(seen["checkpoint"], seen["public_key"])
    # An answer from a cache may be a little older than what was seen.
    (earlier, first), (later, second) = sorted([(size, old_root), (now["size"], root)], key=lambda one: one[0])
    path = (
        [] if earlier == later else get(site, "/books/proof", origin=now["origin"], earlier=earlier, size=later)["path"]
    )
    if not only_grew(earlier, first, later, second, [b64decode(one) for one in path]):
        raise Wrong("the past was changed: today's record does not begin with the one seen before")
    print(f"Only grew: from {earlier:,} to {later:,} entries, and the first {earlier:,} are the same.")
    return now if now["size"] >= size else seen


def watch(site):
    seen = None
    if os.path.exists(SEEN):
        with open(SEEN, encoding="utf-8") as file:
            seen = json.load(file)
    now = check_growth(site, seen)
    with open(f"{SEEN}.new", "w", encoding="utf-8") as file:
        json.dump(now, file, indent=1)
    os.replace(f"{SEEN}.new", SEEN)


def main(arguments):
    if not arguments or len(arguments) > 2 or arguments[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 2
    try:
        if arguments[0].startswith(("http://", "https://")):
            watch(arguments[0])
        else:
            with open(arguments[0], encoding="utf-8") as file:
                held = check_receipt(json.load(file))
            if len(arguments) == 2:
                check_growth(arguments[1], held)
    except Wrong as wrong:
        print(f"NOT GOOD: {wrong}.")
        return 1
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as problem:
        print(f"Could not check: {type(problem).__name__}: {problem}")
        return 1
    print("All good.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
