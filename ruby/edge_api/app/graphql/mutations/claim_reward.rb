# frozen_string_literal: true

module Mutations
  # Gives what a card payment without an account earned to the person who made
  # it: to the signed-in buyer or, with an email address, to whoever signs in
  # with it. The guest token shows that they are the one who paid; an order id
  # would not, since the shop knows that too.
  class ClaimReward < BaseMutation
    V1 = Jwallet::Core::V1

    description "Keep what a payment without an account earned"

    argument :guest_token, String, required: true, description: "From payAsGuest"
    argument :email, String, required: false,
                             description: "Where to keep it for someone who is not signed in. Needed unless the caller is"

    field :reward, Types::EarnedRewardType, description: "Set when it went to the signed-in buyer"
    field :errors, [Types::UserErrorType], null: false

    def resolve(guest_token:, email: nil)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes and try again.") unless within_limit?(:claim_reward)
      return failure(:NOT_ALLOWED, "The shared demo keeps no email addresses.") if SharedDemo.on? && email.present?

      attempt_id = context.fetch(:guest_tokens).attempt_id(guest_token)
      attempt = attempt_id && Checkout.find_attempt(core, attempt_id, deadline: core_deadline)
      return failure(:NOT_FOUND, "This payment is no longer open here.") unless attempt

      owner = email.present? ? { email: email.strip } : { buyer_id: buyer_id! }
      claimed = core.rewards.claim_reward(V1::ClaimRewardRequest.new(order_id: attempt.order_id, **owner),
                                          deadline: core_deadline)
      { reward: claimed.reward, errors: [] }
    rescue GRPC::InvalidArgument
      failure(:INVALID, "Check the email address.")
    rescue GRPC::FailedPrecondition, GRPC::NotFound
      failure(:NOT_FOUND, "This reward has been kept already, or its time is up.")
    end

    private

    def failure(code, message) = { reward: nil, errors: [user_error(code.to_s, message)] }
  end
end
