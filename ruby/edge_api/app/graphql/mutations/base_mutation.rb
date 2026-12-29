# frozen_string_literal: true

module Mutations
  # Base for buyer mutations, with helpers for calling core.
  class BaseMutation < GraphQL::Schema::RelayClassicMutation
    include SignedIn

    object_class Types::BaseObject
    input_object_class Types::BaseInputObject

    def ready?(**args)
      code, message = SharedDemo.refusal(SharedDemo::MUTATIONS, self.class.graphql_name, context[:address].to_s,
                                         amount: args[:amount_minor] || args[:total_minor])
      return true unless code

      raise GraphQL::ExecutionError.new(message, extensions: { "code" => code.upcase })
    end

    private

    def core = context.fetch(:core)
    def core_deadline = CoreClient.deadline

    # What to answer a sign-in with: the token itself, or, for our web server,
    # "cookie" (the controller hands it the token in a header). locks: it asks for a passkey after a while.
    def issue_token(buyer_id, locks: false)
      token = context.fetch(:buyer_tokens).issue(buyer_id, locks:)
      BuyerSessions.unlock(token) if locks
      return token unless context[:cookie_session]

      context[:new_session] = token
      context[:new_session_seconds] = BuyerToken.ttl(locks:)
      "cookie"
    end

    def within_limit?(name) = AddressLimits.allow?(name, context[:address].to_s)

    # The network and browser of this request, for SignInCodeLimits.
    def from = { address: context[:address].to_s, device: RequestOrigin.device }

    def user_error(code, message) = { code:, message: }
  end
end
