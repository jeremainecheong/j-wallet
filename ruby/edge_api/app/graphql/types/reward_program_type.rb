# frozen_string_literal: true

module Types
  # A shop's terms. Backed by a Jwallet::Core::V1::RewardProgram message.
  class RewardProgramType < BaseObject
    graphql_name "RewardProgram"

    field :kind, RewardKindEnum, null: false
    field :every, Int, description: "STAMPS: which visit is on the shop, for example the 10th"
    field :reward_amount, MoneyType, description: "STAMPS: what a full card is worth"
    field :percent_bps, Int, description: "CASHBACK: the share given back, in hundredths of a percent"
    field :min_purchase, MoneyType, null: false, description: "The least purchase that earns; 0 when any does"
    field :expiry_months, Int, null: false, description: "Stamps and credit end this long after the last visit"

    def every = object.every.nonzero?
    def percent_bps = object.percent_bps.nonzero?
    def reward_amount = object.reward_amount_minor.positive? ? money(object.reward_amount_minor) : nil
    def min_purchase = money(object.min_purchase_minor)

    private

    def money(amount_minor) = Jwallet::Core::V1::Money.new(amount_minor:, currency: object.currency)
  end
end
