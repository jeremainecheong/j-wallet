"""Just enough of the protobuf wire format for core's messages.

Generating Python stubs would need grpcio-tools and the protobuf runtime, whose
C extension is not free-threading ready. The messages loadgen sends are small
and stable, so encoding them by field number keeps the client pure Python.
Field numbers come from proto/jwallet/core/v1/*.proto; keep them in step.
"""

from collections.abc import Mapping
from dataclasses import dataclass

VARINT = 0
LEN = 2


def _varint(value: int) -> bytes:
    if value < 0:
        value += 1 << 64  # int64/int32 negatives are ten-byte two's complement
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


def _read_varint(buf: bytes, pos: int) -> tuple[int, int]:
    result = shift = 0
    while True:
        byte = buf[pos]
        pos += 1
        result |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return result, pos
        shift += 7


def encode(fields: Mapping[int, object]) -> bytes:
    """Encodes {field_number: value}. str, bytes, int, bool and nested dicts; None and defaults are skipped."""
    out = bytearray()
    for number, value in sorted(fields.items()):
        if value is None or value == "" or value == 0 or value is False:
            continue
        if isinstance(value, bool | int):
            out += _varint(number << 3 | VARINT) + _varint(int(value))
            continue
        if isinstance(value, Mapping):
            value = encode(value)
        elif isinstance(value, str):
            value = value.encode()
        out += _varint(number << 3 | LEN) + _varint(len(value)) + value
    return bytes(out)


def decode(buf: bytes) -> dict[int, object]:
    """Decodes one message level: varints as int, length-delimited as bytes (decode nested ones again)."""
    fields: dict[int, object] = {}
    pos = 0
    while pos < len(buf):
        tag, pos = _read_varint(buf, pos)
        number, wire = tag >> 3, tag & 7
        if wire == VARINT:
            value, pos = _read_varint(buf, pos)
            if value >= 1 << 63:
                value -= 1 << 64
        elif wire == LEN:
            size, pos = _read_varint(buf, pos)
            value, pos = buf[pos : pos + size], pos + size
        elif wire == 1:  # fixed64
            value, pos = int.from_bytes(buf[pos : pos + 8], "little"), pos + 8
        elif wire == 5:  # fixed32
            value, pos = int.from_bytes(buf[pos : pos + 4], "little"), pos + 4
        else:
            raise ValueError(f"unsupported wire type {wire} for field {number}")
        fields[number] = value
    return fields


def text(fields: Mapping[int, object], number: int) -> str:
    value = fields.get(number, b"")
    return value.decode() if isinstance(value, bytes) else str(value)


# --- jwallet.core.v1 messages -------------------------------------------------


@dataclass(frozen=True, slots=True)
class Money:
    amount_minor: int
    currency: str

    def wire(self) -> dict[int, object]:
        return {1: self.amount_minor, 2: self.currency}

    @classmethod
    def parse(cls, buf: bytes) -> Money:
        fields = decode(buf)
        return cls(int(fields.get(1, 0)), text(fields, 2))


def idempotency(actor: str, key: str) -> dict[int, object]:
    return {1: actor, 2: key}


def open_wallet(owner_id: str, currency: str) -> bytes:
    return encode({1: owner_id, 2: currency})


def get_balance(wallet_id: str) -> bytes:
    return encode({1: wallet_id})


def transfer(actor: str, key: str, from_wallet_id: str, to_wallet_id: str, amount: Money) -> bytes:
    return encode({1: idempotency(actor, key), 2: from_wallet_id, 3: to_wallet_id, 4: amount.wire()})


def fund_for_test(actor: str, key: str, wallet_id: str, amount: Money) -> bytes:
    return encode({1: idempotency(actor, key), 2: wallet_id, 3: amount.wire()})


def create_merchant(actor: str, key: str, name: str, fee_bps: int) -> bytes:
    return encode({1: idempotency(actor, key), 2: name, 3: fee_bps})


def verify_merchant_for_test(actor: str, key: str, merchant_id: str) -> bytes:
    return encode({1: idempotency(actor, key), 2: merchant_id})


def verify_buyer_for_test(actor: str, key: str, buyer_id: str) -> bytes:
    return encode({1: idempotency(actor, key), 2: buyer_id})


ORDER_INTENT_CAPTURE = 1


def create_order(actor: str, key: str, merchant_id: str, amount: Money, reference: str = "") -> bytes:
    return encode({1: idempotency(actor, key), 2: merchant_id, 3: ORDER_INTENT_CAPTURE, 4: amount.wire(), 5: reference})


def pay_with_wallet(actor: str, key: str, order_id: str, wallet_id: str) -> bytes:
    return encode({1: idempotency(actor, key), 2: order_id, 3: wallet_id})


def start_card_payment(actor: str, key: str, order_id: str, payment_method: str) -> bytes:
    return encode({1: idempotency(actor, key), 2: order_id, 3: payment_method})


def get_card_payment(attempt_id: str) -> bytes:
    return encode({1: attempt_id})


def refund_order(actor: str, key: str, order_id: str) -> bytes:
    """CreateRefundRequest for everything that remains of an order."""
    return encode({1: idempotency(actor, key), 5: order_id})


CARD_STATUSES = {
    1: "PENDING",
    2: "REQUIRES_ACTION",
    3: "AUTHORIZED",
    4: "CAPTURE_REQUESTED",
    5: "CANCEL_REQUESTED",
    6: "CAPTURED",
    7: "DECLINED",
    8: "CANCELED",
    9: "UNKNOWN",
    10: "FAILED",
}


def card_attempt(buf: bytes) -> dict[str, object]:
    """CardPaymentAttempt as the dict PaymentWorkflow takes as input (core's CardPayments.to_h keys)."""
    f = decode(buf)
    amount = Money.parse(f.get(7, b""))
    return {
        "attempt_id": text(f, 1),
        "kind": text(f, 2),
        "order_id": text(f, 3),
        "status": CARD_STATUSES.get(int(f.get(4, 0)), "UNSPECIFIED"),
        "payment_intent_id": text(f, 5) or None,
        "amount_minor": amount.amount_minor,
        "currency": amount.currency,
        "capture_method": text(f, 8),
        "stripe_payment_method_id": text(f, 9),
        "failure_code": text(f, 11) or None,
        "created_at": text(f, 15),
    }
