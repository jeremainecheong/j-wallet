# frozen_string_literal: true

module Types
  # One movement of the wallet's balance. Backed by a core ActivityEntry.
  class WalletActivityEntryType < BaseObject
    graphql_name "WalletActivityEntry"

    field :id, ID, null: false
    field :kind, WalletActivityKindEnum, null: false
    field :amount, MoneyType, null: false, description: "Signed: positive adds to the balance, negative takes from it"
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :order_id, ID, description: "The order paid, released or refunded"
    field :order_reference, String, description: "The merchant's own reference for that order"
    field :merchant_name, String
    field :counterparty_id, ID, description: "The other buyer in a transfer"
    field :counterparty_email, String, description: "The other buyer's email in a transfer"
    field :card_brand, String, description: "CARD_PAYMENT or CARD_REFUND with a saved card: its brand, for example visa"
    field :card_last4, String
    field :bank_name, String, description: "The bank behind BANK_TOP_UP or TOP_UP_RETURNED"
    field :bank_last4, String
    field :pending, Boolean, null: false, description: "CARD_REFUND still on its way to the card"

    field :reward, MoneyType, description: "ORDER_PAYMENT or REFUND: the part a shop's reward covered, or got back"
    field :money_request_id, ID, description: "The money request a transfer paid"
    field :note, String, description: "What that request was for"
    field :planned, Boolean, null: false, description: "TRANSFER: its sender had planned it ahead"
    field :journal_id, ID, description: "For sealedReceipt; null for card payments, which have only an order"
    field :pot_name, String, description: "The savings pot money went into or came out of"

    def kind = object.kind.to_s.delete_prefix("ACTIVITY_KIND_").then { |name| name == "UNSPECIFIED" ? "OTHER" : name }
    def created_at = Time.at(object.created_at.seconds, object.created_at.nanos, :nsec).utc
    def order_id = object.order_id.presence
    def order_reference = object.order_reference.presence
    def merchant_name = object.merchant_name.presence
    def counterparty_id = object.counterparty_owner_id.presence
    def counterparty_email = object.counterparty_email.presence
    def money_request_id = object.money_request_id.presence
    def journal_id = object.journal_id.presence
    def pot_name = object.pot_name.presence
    def note = object.note.presence
    def card_brand = object.card_brand.presence
    def card_last4 = object.card_last4.presence
    def bank_name = object.bank_name.presence
    def bank_last4 = object.bank_last4.presence

    def reward
      return unless object.reward_minor.positive?

      object.amount.class.new(amount_minor: object.reward_minor,
                              currency: object.amount.currency)
    end
  end
end
