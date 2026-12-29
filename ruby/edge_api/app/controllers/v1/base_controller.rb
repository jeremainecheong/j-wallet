# frozen_string_literal: true

require "temporalio/client"

module V1
  # The merchant REST API's conventions, Stripe style:
  # - Authentication with a secret API key, as a bearer token or as the
  #   basic-auth username. The dashboard sends a team member's session token
  #   instead, with the merchant in JWallet-Merchant; what they may change
  #   depends on their role.
  # - JWallet-Version header picks the response shape (ApiVersion).
  # - Idempotency-Key header on POST: core records the key in the same
  #   transaction as the effect, so a retry with the same key and the same
  #   parameters returns the first result, and with different parameters is
  #   refused. Without a header each POST gets a fresh key (no protection).
  # - Errors as {"error": {"type", "code", "message", "param", "request_id"}}
  #   (ErrorEnvelope covers requests that never reach a controller).
  # - Lists as {"object": "list", "data", "has_more", "url"}, paged with limit
  #   and starting_after (page_params, render_list).
  # - Per-merchant rate limits shared through Rails.cache (Redis in production).
  class BaseController < ActionController::API
    include ActionController::HttpAuthentication::Basic::ControllerMethods
    include ActionController::HttpAuthentication::Token::ControllerMethods
    include ApiErrors
    include SharedDemo::Controller

    V1 = Jwallet::Core::V1
    IDEMPOTENCY_HEADER = "Idempotency-Key"
    MAX_IDEMPOTENCY_KEY = 255
    MERCHANT_HEADER = "JWallet-Merchant"

    # The permission a team member needs for this controller's writes, or a
    # list of which any one will do. An API key may do everything. Without
    # one, sessions can only read.
    class_attribute :write_permission, instance_accessor: false
    # Any one of these lets a team member read.
    class_attribute :read_permissions, instance_accessor: false, default: %w[business.view].freeze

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
    after_action :record_dashboard_action, if: -> { @team_session && writing? && response.successful? }
    rate_limit to: Integer(ENV.fetch("RATE_LIMIT_PER_SECOND", "25")), within: 1.second,
               by: -> { @team_session&.id || @merchant_id }, # a busy integration must not lock out the dashboard
               with: -> { render_rate_limited }, name: "merchant"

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
      return authenticate_team_member!(secret) if TeamSessions.token?(secret)

      @merchant_id = merchant_for_key(secret)
    end

    # An address that keeps sending wrong keys is turned away before core has
    # to look each one up.
    def merchant_for_key(secret)
      address = CallerAddress.of(request)
      if AddressLimits.spent?(:api_key_refusals, address) && !MerchantApiKeys.cached?(secret)
        raise api_error(429, "rate_limit_error", "rate_limit",
                        "too many requests with an invalid API key; check it and retry later")
      end

      MerchantApiKeys.merchant_id(secret)
    rescue GRPC::Unauthenticated
      AddressLimits.allow?(:api_key_refusals, address)
      raise
    end

    def authenticate_team_member!(token)
      merchant = request.headers[MERCHANT_HEADER].presence or
        raise api_error(400, "invalid_request_error", "merchant_missing", "#{MERCHANT_HEADER} is required with a session")
      @team_session = TeamSessions.resolve(token, merchant_id: merchant, fresh: writing?)
      @merchant_id = @team_session.merchant_id
      allowed!(writing? ? Array(self.class.write_permission) : self.class.read_permissions)
    end

    # Refuses a session with none of these permissions.
    def allowed!(permissions)
      return if permissions.any? { @team_session.allows?(it) }

      raise api_error(403, "permission_error", "permission_denied",
                      "Your role does not allow this. Ask an owner or admin of your team.")
    end

    def writing? = !(request.get? || request.head?)

    def record_dashboard_action
      DashboardActions.record(@team_session, controller: controller_name, action: action_name,
                                             target: params[:order_id] || params[:id] || @rendered_id)
    end

    def api_key_from_request
      authenticate_with_http_token { |token, _| return token }
      authenticate_with_http_basic { |user, _| return user }
      nil
    end

    # Rails calls this after each action; the telemetry middleware reads it.
    def append_info_to_payload(payload)
      super
      request.env[Jwallet::Telemetry::Rack::IDS] = { "merchant_id" => @merchant_id }.compact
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

    def currency_param
      currency = params[:currency].to_s
      return currency.upcase if currency.match?(/\A[a-zA-Z]{3}\z/)

      raise api_error(400, "invalid_request_error", currency.empty? ? "parameter_missing" : "parameter_invalid",
                      "currency must be a three-letter ISO code", param: "currency")
    end

    # limit (1 to 100, unless a list allows more) and starting_after (the last
    # id of the previous page), the same on every paged list. limit 0 tells
    # core to use its default.
    def page_params(max: 100)
      limit = integer_param(:limit, required: false)
      unless limit.nil? || limit.between?(1, max)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "limit must be between 1 and #{max}", param: "limit")
      end

      { limit: limit || 0, starting_after: params[:starting_after].to_s }
    end

    # Runs a paged core call. A cursor that is not in the merchant's own list
    # is a bad parameter, whichever way core reports it, so ids of other
    # merchants cannot be probed through it.
    def paged(cursor_errors: [GRPC::NotFound, GRPC::InvalidArgument], max: 100)
      yield page_params(max:)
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
      @rendered_id = object["id"]
      render json: versioned(object), status:
    end

    def versioned(object) = ApiVersion.downgrade(object, to: @api_version)
  end
end
