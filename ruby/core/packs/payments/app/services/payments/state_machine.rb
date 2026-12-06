# frozen_string_literal: true

module Payments
  # Moves a locked payment attempt forward from what Stripe reports. Runs
  # inside the caller's transaction with the attempt row locked FOR UPDATE.
  #
  #   PENDING -> REQUIRES_ACTION -> AUTHORIZED -> CAPTURE_REQUESTED -> CAPTURED
  #                                            -> CANCEL_REQUESTED  -> CANCELED
  #   any live state -> DECLINED | CANCELED | CAPTURED
  #   any live state -> UNKNOWN -> wherever the lookup or webhook says
  #
  # A report that would move an attempt backwards (a late webhook, a stale
  # lookup) changes nothing, and an ended attempt never changes again, so each
  # outcome takes effect exactly once.
  class StateMachine
    ATTEMPTS = CardPayments::ATTEMPTS
    RANK = {
      "PENDING" => 0, "UNKNOWN" => 0, "REQUIRES_ACTION" => 1, "AUTHORIZED" => 2,
      "CAPTURE_REQUESTED" => 3, "CANCEL_REQUESTED" => 3, "CAPTURED" => 9, "DECLINED" => 9, "FAILED" => 9,
      "CANCELED" => 9
    }.freeze
    REQUESTED = %w[CAPTURE_REQUESTED CANCEL_REQUESTED].freeze

    def initialize(db)
      @db = db
    end

    def apply(row, intent, source:)
      check_belongs!(row, intent)
      remember_intent(row, intent)
      row = @db[ATTEMPTS].where(id: row[:id]).first
      return CardPayments.to_h(row) if CardPayments::TERMINAL.include?(row[:status])

      target = resolve(row, target_for(intent))
      return CardPayments.to_h(row) unless target && forward?(row[:status], target)

      transition(row, target, intent, source)
    end

    def mark_unknown(row, reason)
      return CardPayments.to_h(row) if CardPayments::TERMINAL.include?(row[:status])

      changes = { status: "UNKNOWN", unknown_reason: reason, updated_at: Sequel::CURRENT_TIMESTAMP }
      changes[:unknown_from] = row[:status] unless row[:status] == "UNKNOWN"
      @db[ATTEMPTS].where(id: row[:id]).update(changes)
      CardPayments.to_h(@db[ATTEMPTS].where(id: row[:id]).first)
    end

    def fail(row, code, message)
      return CardPayments.to_h(row) if CardPayments::TERMINAL.include?(row[:status])

      fresh = row[:status] == "PENDING" || (row[:status] == "UNKNOWN" && row[:unknown_from] == "PENDING")
      unless fresh && row[:stripe_payment_intent_id].nil?
        raise CardPayments::InvalidState, "attempt #{row[:id]} has reached Stripe; apply its PaymentIntent instead"
      end

      @db[ATTEMPTS].where(id: row[:id]).update(status: "FAILED", failure_code: code, failure_message: message,
                                               unknown_reason: nil, unknown_from: nil, updated_at: Sequel::CURRENT_TIMESTAMP)
      updated = @db[ATTEMPTS].where(id: row[:id]).first
      CardPayments.settlement_for(updated).failed(@db, updated.merge(previous_status: row[:status]))
      CardPayments.to_h(updated)
    end

    def request(row, to)
      unless row[:status] == "AUTHORIZED"
        raise CardPayments::InvalidState,
              "attempt #{row[:id]} is #{row[:status]}, not AUTHORIZED"
      end

      @db[ATTEMPTS].where(id: row[:id]).update(status: to, updated_at: Sequel::CURRENT_TIMESTAMP)
      CardPayments.to_h(@db[ATTEMPTS].where(id: row[:id]).first)
    end

    private

    # Stripe's PaymentIntent status -> attempt status, or nil for "no news"
    # (processing, or requires_payment_method before any attempt to pay).
    def target_for(intent)
      case intent["status"]
      when "succeeded" then "CAPTURED"
      when "requires_capture" then "AUTHORIZED"
      when "requires_action", "requires_confirmation" then "REQUIRES_ACTION"
      when "canceled" then "CANCELED"
      when "requires_payment_method" then intent["last_payment_error"] ? "DECLINED" : nil
      end
    end

    # A lookup after a lost capture or void request finds the intent still
    # authorized: the request is still owed, so resume it rather than forget it.
    def resolve(row, target)
      return row[:unknown_from] if row[:status] == "UNKNOWN" && target == "AUTHORIZED" && REQUESTED.include?(row[:unknown_from])

      target
    end

    def forward?(current, target)
      return true if current == "UNKNOWN"

      RANK.fetch(target) > RANK.fetch(current)
    end

    def check_belongs!(row, intent)
      claimed = intent.dig("metadata", "jwallet_attempt_id")
      mismatch!(row, "metadata names attempt #{claimed}") if claimed && claimed != row[:id]
      if row[:stripe_payment_intent_id] && row[:stripe_payment_intent_id] != intent["id"]
        mismatch!(row, "it is #{row[:stripe_payment_intent_id]}, not #{intent['id']}")
      end
      mismatch!(row, "amount #{intent['amount']} differs") unless intent["amount"] == row[:amount]
      mismatch!(row, "currency #{intent['currency']} differs") unless intent["currency"].to_s.upcase == row[:currency]
    end

    def mismatch!(row, detail)
      raise CardPayments::Mismatch, "PaymentIntent does not belong to attempt #{row[:id]}: #{detail}"
    end

    def remember_intent(row, intent)
      changes = {}
      changes[:stripe_payment_intent_id] = intent["id"] if row[:stripe_payment_intent_id].nil? && intent["id"]
      changes[:client_secret] = intent["client_secret"] if row[:client_secret].nil? && intent["client_secret"]
      @db[ATTEMPTS].where(id: row[:id]).update(changes) unless changes.empty?
    end

    def transition(row, target, intent, source)
      error = intent["last_payment_error"] || {}
      @db[ATTEMPTS].where(id: row[:id]).update(
        status: target, amount_capturable: Integer(intent["amount_capturable"] || 0),
        failure_code: error["decline_code"] || error["code"] || (target == "CANCELED" ? intent["cancellation_reason"] : nil),
        failure_message: error["message"], unknown_reason: nil, unknown_from: nil, updated_at: Sequel::CURRENT_TIMESTAMP
      )
      updated = @db[ATTEMPTS].where(id: row[:id]).first
      settle(updated.merge(previous_status: row[:status], unknown_from: row[:unknown_from]), target, intent, source)
      CardPayments.to_h(updated)
    end

    def settle(attempt, target, intent, source)
      handler = CardPayments.settlement_for(attempt)
      case target
      when "CAPTURED" then handler.captured(@db, attempt, capture_from(intent, source))
      when "DECLINED", "FAILED", "CANCELED" then handler.failed(@db, attempt)
      when "AUTHORIZED" then handler.authorized(@db, attempt) if handler.respond_to?(:authorized)
      end
    end

    def capture_from(intent, source)
      charge = intent["latest_charge"]
      {
        amount_minor: Integer(intent["amount_received"] || intent["amount"]),
        stripe_charge_id: charge.is_a?(Hash) ? charge["id"] : charge,
        payment_intent_id: intent["id"], source:
      }
    end
  end
end
