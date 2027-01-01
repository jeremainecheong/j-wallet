# frozen_string_literal: true

module Jwallet
  module Ops
    module Types
      # Why something was stopped: which rule, how many points, and in words.
      class RiskReason < BaseObject
        field :rule, String, null: false, hash_key: "rule"
        field :points, Int, null: false, hash_key: "points"
        field :text, String, null: false, hash_key: "text"
      end

      class RiskCheck < BaseObject
        description "One payment, top-up, transfer or payout as the fraud checks saw it"
        field :id, ID, null: false
        field :operation, String, null: false, description: "card_payment, wallet_payment, top_up, transfer or payout"
        field :action, String, null: false, description: "ALLOW, HOLD or BLOCK"
        field :enforced, Boolean, null: false, description: "False when the checks only watched"
        field :score, Int, null: false
        field :reasons, [RiskReason], null: false
        field :amount_minor, Money, null: false, hash_key: :amount
        field :currency, String, null: false
        field :outcome, String, description: "DECLINED by the bank, or DISPUTED by the card's owner"
        field :created_at, Time, null: false
      end

      class RiskReview < BaseObject
        description "Something a person has to decide about, or has decided"
        field :id, ID, null: false
        field :operation, String, null: false
        field :status, String, null: false, description: "OPEN, APPROVED, DECLINED, or CLOSED by other events"
        field :score, Int, null: false
        field :reasons, [RiskReason], null: false
        field :amount_minor, Money, null: false, hash_key: :amount
        field :currency, String, null: false
        field :buyer_id, ID
        field :counterparty_id, ID, description: "Who a transfer is for"
        field :merchant_id, ID
        field :merchant_name, String
        field :order_id, ID
        field :reference_id, ID
        field :tries, Int, null: false, description: "How often it was tried while it waited"
        field :decided_by, String
        field :decided_at, Time
        field :note, String
        field :created_at, Time, null: false
        field :signals, Json, null: false, description: "The facts it was scored on"
        field :rememberable, [String], null: false, description: "What can go on a list from here"
        field :earlier, [RiskCheck], null: false, description: "What the same customer, or shop, did before"

        def check = @check ||= context[:queries].risk.check(object[:assessment_id]) || {}
        def signals = check[:signals] || {}

        def rememberable
          return %w[merchant] if object[:operation] == "payout"

          [("buyer" if object[:buyer_id]), ("card" if check[:has_card]), ("device" if check[:has_device])].compact
        end

        def earlier = context[:queries].risk.earlier(object)
      end

      class RiskSummary < BaseObject
        field :waiting, Int, null: false
        field :oldest_waiting_at, Time
        field :checked, Int, null: false, description: "In the last day, as are the ones below"
        field :held, Int, null: false
        field :stopped, Int, null: false
        field :degraded, Int, null: false, description: "Decided by amount alone, because the facts could not be read"
      end

      class RiskFinding < BaseObject
        description "Something that shows only across many payments"
        field :id, ID, null: false
        field :pattern, String, null: false, description: "testing_wave, passed_along, card_money_moved or takeover_spree"
        field :kind, String, null: false, description: "Who or what it is about: buyer, address or guests"
        field :buyer_id, ID, description: "The customer in the middle of it"
        field :evidence, Json, null: false, description: "How many people, shops and transfers, and how much money"
        field :first_at, Time, null: false
        field :seen_at, Time, null: false
        field :expires_at, Time, null: false, description: "Until when it counts towards other checks"

        def id = object.values_at(:pattern, :kind, :value).join(":")
        def buyer_id = (object[:value] if object[:kind] == "buyer")
      end

      class RiskEntry < BaseObject
        description "Somebody or something that is always stopped or always let through"
        field :id, ID, null: false
        field :kind, String, null: false, description: "buyer, merchant, card, address or device"
        field :value, String, null: false
        field :treatment, String, null: false, description: "BLOCK or TRUST"
        field :note, String, null: false
        field :created_by, String, null: false
        field :created_at, Time, null: false
      end

      class RiskRule < BaseObject
        description "A rule staff wrote"
        field :id, ID, null: false
        field :name, String, null: false
        field :operation, String, null: false
        field :conditions, Json, null: false
        field :action, String, null: false
        field :created_by, String, null: false
        field :created_at, Time, null: false
      end

      class RiskView < GraphQL::Schema::Enum
        value "OPEN"
        value "SETTLED"
      end
    end
  end
end
