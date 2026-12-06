# frozen_string_literal: true

module Disputes
  # Reads the fields core needs from a Stripe dispute object (a Hash with
  # string keys, as dispute.to_hash or a webhook's data.object gives it).
  class StripeObject
    attr_reader :raw

    def initialize(raw)
      raise InvalidRequest, "dispute must be a Stripe dispute object" unless raw.is_a?(Hash) && raw["object"] == "dispute"

      @raw = raw
    end

    def id = raw.fetch("id")
    def amount = Integer(raw.fetch("amount"))
    def currency = raw.fetch("currency").upcase
    def reason = raw["reason"].to_s
    def charge_id = expandable_id(raw.fetch("charge"))
    def payment_intent_id = raw["payment_intent"] && expandable_id(raw["payment_intent"])
    def created_at = Time.at(Integer(raw.fetch("created"))).utc

    def status
      status = raw.fetch("status").upcase
      raise InvalidRequest, "unknown dispute status #{raw['status']}" unless STATUSES.include?(status)

      status
    end

    def evidence_due_by
      due = raw.dig("evidence_details", "due_by")
      due && Time.at(Integer(due)).utc
    end

    # Stripe lists one balance transaction per movement of money: a negative
    # one when it withdraws the disputed amount (its fee is the dispute fee),
    # a positive one when it reinstates it.
    def withdrawal = balance_transactions.find { |bt| bt.fetch("amount").negative? }
    def reinstatement = balance_transactions.find { |bt| bt.fetch("amount").positive? }

    def balance_transactions
      Array(raw["balance_transactions"]).grep(Hash)
    end

    private

    def expandable_id(value) = value.is_a?(Hash) ? value.fetch("id") : value.to_s
  end
end
