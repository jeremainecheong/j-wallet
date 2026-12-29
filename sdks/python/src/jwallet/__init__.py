"""The J-Wallet API.

Start with a client::

    from jwallet import JWallet

    jwallet = JWallet()  # reads JWALLET_API_KEY
    order = jwallet.orders.create(amount=4200, currency="usd")

and check webhooks with webhooks.construct_event.
"""

from . import types, webhooks
from ._client import JWallet
from ._errors import (
    APIError,
    AuthenticationError,
    ConflictError,
    ConnectionError,
    IdempotencyError,
    InvalidRequestError,
    JWalletError,
    NotFoundError,
    RateLimitError,
    SignatureVerificationError,
)
from ._http import API_VERSION
from ._http import LIBRARY_VERSION as __version__
from .webhooks import construct_event, generate_test_header

__all__ = [
    "API_VERSION",
    "APIError",
    "AuthenticationError",
    "ConflictError",
    "ConnectionError",
    "IdempotencyError",
    "InvalidRequestError",
    "JWallet",
    "JWalletError",
    "NotFoundError",
    "RateLimitError",
    "SignatureVerificationError",
    "__version__",
    "construct_event",
    "generate_test_header",
    "types",
    "webhooks",
]
