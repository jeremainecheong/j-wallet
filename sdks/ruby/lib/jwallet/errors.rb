# frozen_string_literal: true

module JWallet
  # Every error this library raises.
  class Error < StandardError; end

  # The API answered with an error. Branch on code; message is for people.
  class APIError < Error
    attr_reader :status, :type, :code, :param, :request_id

    def initialize(status, body, request_id = nil)
      super(body["message"] || "J-Wallet answered HTTP #{status}")
      @status = status
      @type = body["type"] || "unknown"
      @code = body["code"] || "http_#{status}"
      @param = body["param"]
      # Quote this when you ask for help.
      @request_id = body["request_id"] || request_id
    end

    def self.build(status, body, request_id)
      kind = body["type"] == "idempotency_error" ? IdempotencyError : BY_STATUS.fetch(status, APIError)
      kind.new(status, body, request_id)
    end
  end

  # 401: the API key is missing or wrong.
  class AuthenticationError < APIError; end
  # 400: a parameter is missing or invalid.
  class InvalidRequestError < APIError; end
  # 404: there is no such object, or it is not yours.
  class NotFoundError < APIError; end
  # 409: the object is not in a state that allows this.
  class ConflictError < APIError; end
  # The idempotency key was already used with different parameters.
  class IdempotencyError < APIError; end
  # 429, after the automatic retries.
  class RateLimitError < APIError; end

  class APIError
    BY_STATUS = { 400 => InvalidRequestError, 401 => AuthenticationError, 404 => NotFoundError, 409 => ConflictError,
                  429 => RateLimitError }.freeze
  end

  # No answer arrived, after the automatic retries. The request may still have
  # taken effect: repeat it with the same idempotency_key, which this carries.
  class ConnectionError < Error
    attr_reader :idempotency_key

    def initialize(message, idempotency_key = nil)
      super(message)
      @idempotency_key = idempotency_key
    end
  end

  # The webhook was not signed with your endpoint's secret, or is too old.
  # Answer it with HTTP 400.
  class SignatureVerificationError < Error; end
end
