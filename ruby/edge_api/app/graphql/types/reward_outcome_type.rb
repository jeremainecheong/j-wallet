# frozen_string_literal: true

module Types
  # What a payment did to the buyer's reward: { outcome: core's message, currency: }.
  class RewardOutcomeType < BaseObject
    graphql_name "RewardOutcome"

    field :used, MoneyType, null: false
    field :earned, MoneyType, null: false, description: "Credit earned, a full card's included"
    field :stamps_earned, Int, null: false
    field :stamps, Int, null: false, description: "On the card after this payment"
    field :credit, MoneyType, null: false, description: "Left to spend at this shop"

    def used = money(outcome.used_minor)
    def earned = money(outcome.earned_minor)
    def credit = money([outcome.credit_minor, 0].max)
    def stamps_earned = outcome.stamps_earned
    def stamps = outcome.stamps

    private

    def outcome = object.fetch(:outcome)
    def money(amount_minor) = Jwallet::Core::V1::Money.new(amount_minor:, currency: object.fetch(:currency))
  end
end
