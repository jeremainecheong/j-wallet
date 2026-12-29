# frozen_string_literal: true

# Errors as {"error": {"type", "code", "message", "param", "request_id"}}, for the merchant
# API and the dashboard's endpoints. core's refusals become HTTP statuses.
module ApiErrors
  extend ActiveSupport::Concern

  # gRPC status -> [HTTP status, error type, default code]. core puts a
  # stable reason in the error-code trailer, which overrides the default.
  GRPC_ERRORS = {
    GRPC::InvalidArgument => [400, "invalid_request_error", "parameter_invalid"],
    GRPC::NotFound => [404, "invalid_request_error", "resource_missing"],
    GRPC::Unauthenticated => [401, "authentication_error", "api_key_invalid"],
    GRPC::PermissionDenied => [403, "permission_error", "permission_denied"],
    GRPC::FailedPrecondition => [409, "invalid_request_error", "state_conflict"],
    GRPC::ResourceExhausted => [429, "rate_limit_error", "rate_limit"],
    GRPC::Aborted => [409, "api_error", "contention"],
    GRPC::Unimplemented => [501, "invalid_request_error", "not_implemented"]
  }.freeze
  UNKNOWN_OUTCOME = [GRPC::Unavailable, GRPC::DeadlineExceeded].freeze
  UNAVAILABLE_MESSAGE = "J-Wallet could not complete the request in time; it may or may not have taken effect. " \
                        "Retry with the same Idempotency-Key."

  class ApiError < StandardError
    attr_reader :status, :type, :code, :param

    def initialize(status:, type:, code:, message:, param: nil)
      super(message)
      @status = status
      @type = type
      @code = code
      @param = param
    end
  end

  included do
    rescue_from ApiError, with: :render_api_error
    rescue_from GRPC::BadStatus, with: :render_grpc_error
  end

  private

  def api_error(status, type, code, message, param: nil)
    ApiError.new(status:, type:, code:, message:, param:)
  end

  def render_api_error(error)
    render_error(error.status, error.type, error.code, error.message, param: error.param)
  end

  def render_grpc_error(error)
    unknown_outcome = UNKNOWN_OUTCOME.any? { error.is_a?(it) }
    return render_error(503, "api_error", "service_unavailable", UNAVAILABLE_MESSAGE) if unknown_outcome

    status, type, default_code = GRPC_ERRORS[error.class]
    unless status
      Rails.logger.error("core call failed: #{error.class}: #{error.details}")
      return render_error(500, "api_error", "internal_error", "internal error")
    end

    code = (error.metadata["error-code"] if error.metadata.is_a?(Hash)) || default_code
    type = "idempotency_error" if code == "idempotency_key_reused"
    render_error(status, type, code, error.details, param: (param_at_fault(error.details) if code == "parameter_invalid"))
  end

  # core's messages open with the parameter they are about: "return_url must be ...".
  def param_at_fault(message)
    name = message[/\A[a-z_]+/]
    name if name && request.request_parameters.key?(name)
  end

  def render_rate_limited
    response.headers["Retry-After"] = "1"
    render_error(429, "rate_limit_error", "rate_limit", "too many requests; slow down and retry")
  end

  def render_error(status, type, code, message, param: nil)
    render json: ErrorEnvelope.body(type:, code:, message:, param:, request_id: request.request_id), status:
  end
end
