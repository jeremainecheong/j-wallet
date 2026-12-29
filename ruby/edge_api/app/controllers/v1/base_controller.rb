# frozen_string_literal: true

require "digest"
require "temporalio/client"

module V1
  # The merchant REST API's conventions, Stripe style:
  # - Authentication with a secret API key, as a bearer token or as the
  #   basic-auth username.
  # - JWallet-Version header picks the response shape (ApiVersion).
  # - Idempotency-Key header on POST: core records the key in the same
  #   transaction as the effect, so a retry with the same key and the same
  #   parameters returns the first result, and with different parameters is
  #   refused. Without a header each POST gets a fresh key (no protection).
  # - Errors as {"error": {"type", "code", "message", "param", "request_id"}}
  #   (ApiErrors covers requests that never reach a controller).
  # - Lists as {"object": "list", "data", "has_more", "url"}, paged with limit
  #   and starting_after (page_params, render_list).
  # - Per-merchant rate limits shared through Rails.cache (Redis in production).
  class BaseController < ActionController::API
    include ActionController::HttpAuthentication::Basic::ControllerMethods
    include ActionController::HttpAuthentication::Token::ControllerMethods

    V1 = Jwallet::Core::V1
    IDEMPOTENCY_HEADER = "Idempotency-Key"
    MAX_IDEMPOTENCY_KEY = 255
    API_KEY_CACHE_TTL = 60.seconds # how long a revoked key may keep working
    UNAVAILABLE_MESSAGE = "J-Wallet could not complete the request in time; it may or may not have taken effect. " \
                          "Retry with the same #{IDEMPOTENCY_HEADER}.".freeze

    # gRPC status -> [HTTP status, error type, default code]. core puts a
    # stable reason in the error-code trailer, which overrides the default.
    GRPC_ERRORS = {
      GRPC::InvalidArgument => [400, "invalid_request_error", "parameter_invalid"],
      GRPC::NotFound => [404, "invalid_request_error", "resource_missing"],
      GRPC::Unauthenticated => [401, "authentication_error", "api_key_invalid"],
      GRPC::FailedPrecondition => [409, "invalid_request_error", "state_conflict"],
      GRPC::Aborted => [409, "api_error", "contention"],
      GRPC::Unimplemented => [501, "invalid_request_error", "not_implemented"]
    }.freeze
    UNKNOWN_OUTCOME = [GRPC::Unavailable, GRPC::DeadlineExceeded].freeze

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

    rescue_from ApiError, with: :render_api_error
    rescue_from GRPC::BadStatus, with: :render_grpc_error
    # Temporal unreachable after core committed: the retry (same key) replays
    # core's answer and starts or signals the workflow again.
    rescue_from Temporalio::Error::RPCError do |e|
      Rails.logger.error("temporal call failed: #{e.class}: #{e.message}")
      render_error(503, "api_error", "service_unavailable", UNAVAILABLE_MESSAGE)
    end
    rescue_from ApiVersion::Unknown do |e|
      render_error(400, "invalid_request_error", "api_version_invalid", e.message)
    end

    before_action :set_api_version
    before_action :authenticate_merchant!
    rate_limit to: Integer(ENV.fetch("RATE_LIMIT_PER_SECOND", "25")), within: 1.second,
               by: -> { @merchant_id }, with: -> { render_rate_limited },
               name: "merchant"

    INT64_MAX = (2**63) - 1
    INT64_MIN = -(2**63)

    attr_reader :merchant_id

    private

    def set_api_version
      @api_version = ApiVersion.resolve(request.headers[ApiVersion::HEADER])
      response.headers[ApiVersion::HEADER] = @api_version
    end

    def authenticate_merchant!
      secret = api_key_from_request
      raise api_error(401, "authentication_error", "api_key_missing", "provide your API key as a bearer token") if secret.blank?

      @merchant_id = Rails.cache.fetch("api_key:#{Digest::SHA256.hexdigest(secret)}", expires_in: API_KEY_CACHE_TTL) do
        CoreClient.merchants.authenticate_api_key(V1::AuthenticateApiKeyRequest.new(secret:),
                                                  deadline: CoreClient.deadline).merchant_id
      end
    end

    def api_key_from_request
      authenticate_with_http_token { |token, _| return token }
      authenticate_with_http_basic { |user, _| return user }
      nil
    end

    # The idempotency context for a mutating core call. Keys are scoped to
    # the merchant, so two merchants can use the same key.
    def idempotency
      key = request.headers[IDEMPOTENCY_HEADER].presence || SecureRandom.uuid
      if key.length > MAX_IDEMPOTENCY_KEY
        raise api_error(400, "idempotency_error", "idempotency_key_invalid",
                        "#{IDEMPOTENCY_HEADER} must be at most #{MAX_IDEMPOTENCY_KEY} characters")
      end

      V1::IdempotencyContext.new(actor: "merchant:#{merchant_id}", key:)
    end

    # Another merchant's order is reported as missing, not forbidden, so ids
    # cannot be probed.
    def own_order!(id)
      order = CoreClient.orders.get_order(V1::GetOrderRequest.new(id: id.to_s), deadline: CoreClient.deadline).order
      return order if order.merchant_id == merchant_id

      raise api_error(404, "invalid_request_error", "resource_missing", "order #{id} not found", param: "id")
    end

    def integer_param(name, required: true)
      value = params[name]
      return nil if value.blank? && !required

      integer = value.is_a?(Integer) ? value : Integer(value.to_s, 10, exception: false)
      # Amounts travel as protobuf int64; anything wider would fail to encode.
      return integer if integer&.between?(INT64_MIN, INT64_MAX)

      raise api_error(400, "invalid_request_error", value.blank? ? "parameter_missing" : "parameter_invalid",
                      "#{name} must be an integer", param: name.to_s)
    end

    # limit (1 to 100) and starting_after (the last id of the previous page),
    # the same on every paged list. limit 0 tells core to use its default.
    def page_params
      limit = integer_param(:limit, required: false)
      unless limit.nil? || limit.between?(1, 100)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "limit must be between 1 and 100", param: "limit")
      end

      { limit: limit || 0, starting_after: params[:starting_after].to_s }
    end

    # Runs a paged core call. A cursor that is not in the merchant's own list
    # is a bad parameter, whichever way core reports it, so ids of other
    # merchants cannot be probed through it.
    def paged(cursor_errors: [GRPC::NotFound, GRPC::InvalidArgument])
      yield page_params
    rescue *cursor_errors
      raise if params[:starting_after].blank?

      raise api_error(400, "invalid_request_error", "parameter_invalid",
                      "starting_after must be the id of an object in this list", param: "starting_after")
    end

    def render_list(url, data, has_more: false, **extra)
      render json: { object: "list", url:, has_more:, data: data.map { versioned(it) }, **extra }
    end

    # Renders a resource in the requested version.
    def render_resource(object, status: :ok)
      render json: versioned(object), status:
    end

    def versioned(object) = ApiVersion.downgrade(object, to: @api_version)

    def api_error(status, type, code, message, param: nil)
      ApiError.new(status:, type:, code:, message:, param:)
    end

    def render_api_error(error)
      render_error(error.status, error.type, error.code, error.message, param: error.param)
    end

    def render_grpc_error(error)
      if UNKNOWN_OUTCOME.any? { error.is_a?(it) }
        return render_error(503, "api_error", "service_unavailable", UNAVAILABLE_MESSAGE)
      end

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
      render json: ApiErrors.body(type:, code:, message:, param:, request_id: request.request_id), status:
    end
  end
end
