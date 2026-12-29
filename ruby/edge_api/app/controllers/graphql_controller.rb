# frozen_string_literal: true

# POST /graphql: the buyer API. Buyers authenticate with
# "Authorization: Bearer <token>" from demoSignIn; merchant API keys do not
# apply here.
#
# Browsers go through our web server, which keeps the token in a cookie page
# scripts cannot read. For it, a new token is sent in the X-Buyer-Session
# response header and the answer itself says only "cookie".
class GraphqlController < ApplicationController
  before_action :limit_address!
  before_action { RequestOrigin.read(request, address) }

  def execute
    query = params[:query]
    return bad_request("query must be a string") unless query.is_a?(String)

    context = graphql_context
    result = JwalletSchema.execute(query, variables: variables, operation_name: params[:operationName], context:)
    if context[:new_session]
      response.headers["X-Buyer-Session"] = context[:new_session]
      response.headers["X-Buyer-Session-Seconds"] = context[:new_session_seconds].to_s
    end
    GraphqlTelemetry.describe(request.env, result)
    render json: result
  rescue JSON::ParserError
    bad_request("variables must be a JSON object")
  end

  private

  def graphql_context
    tokens = BuyerToken.default
    token = request.authorization.to_s.delete_prefix("Bearer ").strip
    session = tokens.session(token)
    buyer_id = BuyerSessions.buyer_id(CoreClient, session, token)
    locked = buyer_id && BuyerSessions.locked?(session, token)
    {
      core: CoreClient,
      buyer_tokens: tokens,
      guest_tokens: GuestPaymentToken.default,
      gift_tokens: GiftToken.default,
      buyer_id: (buyer_id unless locked),
      # Signed in, but the wallet is locked: whose it is, for the passkey that opens it.
      locked_buyer_id: (buyer_id if locked),
      buyer_token: token,
      buyer_session: session,
      cookie_session: CallerAddress.web_server?(request),
      address:,
      workflows: PaymentWorkflows,
      identity_checks: IdentityVerifications,
      saved_cards: SavedCardWorkflows,
      user_agent: request.user_agent.to_s.first(500).presence || "unknown",
      demo_sign_in: ENV["JWALLET_ALLOW_DEMO_SIGNIN"] == "1",
      show_sign_in_codes: ENV["JWALLET_SHOW_SIGN_IN_CODES"] == "1",
      demo_inbox: ENV["JWALLET_DEMO_INBOX"] == "1"
    }
  end

  def address = @address ||= CallerAddress.of(request)

  def limit_address!
    return if AddressLimits.allow?(:buyer_api, address)

    error = { message: "Too many requests. Wait a minute and try again.", extensions: { code: "RATE_LIMITED" } }
    render json: { errors: [error] }, status: :too_many_requests
  end

  def bad_request(message)
    render json: { errors: [{ message: }] }, status: :bad_request
  end

  def variables
    case (raw = params[:variables])
    when String
      parsed = raw.empty? ? {} : JSON.parse(raw)
      parsed.is_a?(Hash) ? parsed : raise(JSON::ParserError, "variables must be an object")
    when ActionController::Parameters then raw.to_unsafe_h
    when Hash then raw
    else {}
    end
  end
end
