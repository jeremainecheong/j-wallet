import type { ApiError } from "./types.ts";

/** Every error this library throws. */
export class JWalletError extends Error {
  constructor(message: string, options?: ErrorOptions) {
    super(message, options);
    this.name = new.target.name;
  }
}

/** The API answered with an error. Branch on `code`; `message` is for people. */
export class APIError extends JWalletError {
  readonly status: number;
  readonly type: ApiError["type"] | "unknown";
  readonly code: string;
  readonly param: string | undefined;
  /** Quote this when you ask for help. */
  readonly requestId: string | undefined;

  constructor(status: number, body: Partial<ApiError>, requestId?: string) {
    super(body.message ?? `J-Wallet answered HTTP ${status}`);
    this.status = status;
    this.type = body.type ?? "unknown";
    this.code = body.code ?? `http_${status}`;
    this.param = body.param;
    this.requestId = body.request_id ?? requestId;
  }
}

/** 401: the API key is missing or wrong. */
export class AuthenticationError extends APIError {}
/** 400: a parameter is missing or invalid. */
export class InvalidRequestError extends APIError {}
/** 404: there is no such object, or it is not yours. */
export class NotFoundError extends APIError {}
/** 409: the object is not in a state that allows this. */
export class ConflictError extends APIError {}
/** The idempotency key was already used with different parameters. */
export class IdempotencyError extends APIError {}
/** 429, after the automatic retries. */
export class RateLimitError extends APIError {}

/**
 * No answer arrived, after the automatic retries. The request may still have taken effect: repeat it with the same
 * idempotencyKey, which this error carries.
 */
export class ConnectionError extends JWalletError {
  readonly idempotencyKey: string | undefined;

  constructor(message: string, idempotencyKey: string | undefined, options?: ErrorOptions) {
    super(message, options);
    this.idempotencyKey = idempotencyKey;
  }
}

/** The webhook was not signed with your endpoint's secret, or is too old. Answer it with HTTP 400. */
export class SignatureVerificationError extends JWalletError {}

export function apiError(status: number, body: Partial<ApiError>, requestId?: string): APIError {
  if (body.type === "idempotency_error") return new IdempotencyError(status, body, requestId);
  const kinds: Record<number, typeof APIError> = {
    400: InvalidRequestError,
    401: AuthenticationError,
    404: NotFoundError,
    409: ConflictError,
    429: RateLimitError,
  };
  return new (kinds[status] ?? APIError)(status, body, requestId);
}
