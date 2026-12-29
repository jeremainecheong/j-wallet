# frozen_string_literal: true

module Types
  # What paying an order did to a reward. Backed by a Jwallet::Core::V1::EarnedReward message.
  class EarnedRewardType < BaseObject
    graphql_name "EarnedReward"

    field :merchant_name, String, null: false
    field :program, RewardProgramType, null: false, description: "The terms it was earned under"
    field :used, MoneyType, null: false
    field :earned, MoneyType, null: false, description: "Credit earned, a full card's included"
    field :stamps_earned, Int, null: false
    field :stamps, Int, null: false, description: "On the card now; 0 until it is claimed"
    field :credit, MoneyType, null: false, description: "To spend at this shop now; 0 until it is claimed"
    field :claim_until, GraphQL::Types::ISO8601DateTime,
          description: "Set while it belongs to nobody: paid without an account and not claimed. claimReward keeps it"

    def used = money(object.used_minor)
    def earned = money(object.earned_minor)
    def credit = money([object.credit_minor, 0].max)
    def claim_until = object.claim_until && Time.at(object.claim_until.seconds).utc

    private

    def money(amount_minor) = Jwallet::Core::V1::Money.new(amount_minor:, currency: object.program.currency)
  end
end
