"""Everything this library raises."""

from __future__ import annotations

from typing import Any


class JWalletError(Exception):
    """Base class of every error here."""


class APIError(JWalletError):
    """The API answered with an error. Branch on ``code``; the message is for people."""

    def __init__(self, status: int, body: dict[str, Any], request_id: str | None = None) -> None:
        super().__init__(body.get("message") or f"J-Wallet answered HTTP {status}")
        self.status = status
        self.type: str = body.get("type") or "unknown"
        self.code: str = body.get("code") or f"http_{status}"
        self.param: str | None = body.get("param")
        #: Quote this when you ask for help.
        self.request_id: str | None = body.get("request_id") or request_id


class AuthenticationError(APIError):
    """401: the API key is missing or wrong."""


class InvalidRequestError(APIError):
    """400: a parameter is missing or invalid."""


class NotFoundError(APIError):
    """404: there is no such object, or it is not yours."""


class ConflictError(APIError):
    """409: the object is not in a state that allows this."""


class IdempotencyError(APIError):
    """The idempotency key was already used with different parameters."""


class RateLimitError(APIError):
    """429, after the automatic retries."""


class ConnectionError(JWalletError):  # noqa: A001 - jwallet.ConnectionError reads well
    """No answer arrived, after the automatic retries.

    The request may still have taken effect: repeat it with the same ``idempotency_key``, which this error carries.
    """

    def __init__(self, message: str, idempotency_key: str | None = None) -> None:
        super().__init__(message)
        self.idempotency_key = idempotency_key


class SignatureVerificationError(JWalletError):
    """The webhook was not signed with your endpoint's secret, or is too old. Answer it with HTTP 400."""


_BY_STATUS: dict[int, type[APIError]] = {
    400: InvalidRequestError,
    401: AuthenticationError,
    404: NotFoundError,
    409: ConflictError,
    429: RateLimitError,
}


def api_error(status: int, body: dict[str, Any], request_id: str | None) -> APIError:
    kind = IdempotencyError if body.get("type") == "idempotency_error" else _BY_STATUS.get(status, APIError)
    return kind(status, body, request_id)
