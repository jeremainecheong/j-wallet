# frozen_string_literal: true

# POST /graphql: the buyer API. Buyers authenticate with
# "Authorization: Bearer <token>" from demoSignIn; merchant API keys do not
# apply here.
class GraphqlController < ApplicationController
  def execute
    query = params[:query]
    return bad_request("query must be a string") unless query.is_a?(String)

    result = JwalletSchema.execute(query, variables: variables, operation_name: params[:operationName],
                                          context: graphql_context)
    GraphqlTelemetry.describe(request.env, result)
    render json: result
  rescue JSON::ParserError
    bad_request("variables must be a JSON object")
  end

  private

  def graphql_context
    tokens = BuyerToken.default
    {
      core: CoreClient,
      buyer_tokens: tokens,
      buyer_id: BuyerSessions.buyer_id(CoreClient, tokens.session(request.authorization.to_s.delete_prefix("Bearer ").strip)),
      workflows: PaymentWorkflows,
      identity_checks: IdentityVerifications,
      saved_cards: SavedCardWorkflows,
      demo_sign_in: ENV["JWALLET_ALLOW_DEMO_SIGNIN"] == "1",
      show_sign_in_codes: ENV["JWALLET_SHOW_SIGN_IN_CODES"] == "1",
      demo_inbox: ENV["JWALLET_DEMO_INBOX"] == "1"
    }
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
