# frozen_string_literal: true

# POST /graphql: the buyer API. Buyers authenticate with
# "Authorization: Bearer <token>" from demoSignIn; merchant API keys do not
# apply here.
class GraphqlController < ApplicationController
  def execute
    result = JwalletSchema.execute(params[:query], variables: variables, operation_name: params[:operationName],
                                                   context: graphql_context)
    render json: result
  end

  private

  def graphql_context
    tokens = BuyerToken.default
    {
      core: CoreClient,
      buyer_tokens: tokens,
      buyer_id: tokens.verify(request.authorization.to_s.delete_prefix("Bearer ").strip),
      workflows: PaymentWorkflows,
      demo_sign_in: ENV["JWALLET_ALLOW_DEMO_SIGNIN"] == "1"
    }
  end

  def variables
    case (raw = params[:variables])
    when String then raw.empty? ? {} : JSON.parse(raw)
    when ActionController::Parameters then raw.to_unsafe_h
    when Hash then raw
    else {}
    end
  end
end
