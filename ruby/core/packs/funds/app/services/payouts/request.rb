# frozen_string_literal: true

module Payouts
  # A payout the shop asks for: part or all of its balance, instantly for a
  # fee or the standard way for free. Everything Options says is checked
  # again here, in the SERIALIZABLE transaction that takes the money, so two
  # people asking at once, or the daily run at the same moment, can never pay
  # the same money twice.
  class Request
    OPERATION = "payouts.request"
    # Final for the key: a late copy must not go out after the shop was told no.
    REFUSALS = { Refused => %i[code message], **Risk::REFUSALS }.freeze
    MESSAGES = {
      "not_eligible" => "this business cannot receive payouts yet",
      "bank_changed" => "your bank details changed less than a day ago; payouts start again a day after the change",
      "in_progress" => "a payout is already being sent; wait for it to finish",
      "nothing_to_pay" => "there is not enough in the balance to pay out",
      "bank_unknown" => "we are still confirming your bank account",
      "bank_unsupported" => "your bank does not take instant payouts",
      "bank_new" => "instant payouts open once a regular payout has reached this bank account",
      "open_disputes" => "instant payouts are paused while several payments are disputed",
      "daily_limit" => "today's instant payouts are used up",
      "switched_off" => "instant payouts are switched off at the moment; a standard one is free"
    }.freeze

    def initialize(db)
      @db = db
    end

    # gross: what leaves the balance, fee included. fee: what the person was
    # shown; a different fee now refuses the payout instead of charging it.
    def call(actor:, key:, merchant_id:, currency:, gross:, method:, fee:, requested_by: nil)
      validate!(merchant_id, gross, method, fee, requested_by)
      params = { merchant_id:, currency:, gross:, method:, fee: }
      amount = Jwallet::Shared::Money.new(amount_minor: gross, currency:)
      risk = Risk.check(operation: "payout", actor:, key:, amount:, merchant_id:)
      result = Idempotency.settle(@db, actor:, operation: OPERATION, key:, params:, refusals: REFUSALS) do
        create(**params, requested_by:) { risk.enforce!(@db) }
      end
      risk.record(result.fetch("payout_id"))
      Payouts.to_h(Payouts.find!(@db, result.fetch("payout_id")))
    end

    private

    def validate!(merchant_id, gross, method, fee, requested_by)
      raise InvalidRequest, "merchant_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(merchant_id)
      raise InvalidRequest, "amount must be at least #{MINIMUM}" unless gross.is_a?(Integer) && gross >= MINIMUM
      raise InvalidRequest, "method must be standard or instant" unless METHODS.include?(method)
      raise InvalidRequest, "fee must not be negative" unless fee.is_a?(Integer) && !fee.negative?
      raise InvalidRequest, "requested_by must be a UUID" unless requested_by.nil? || Jwallet::Shared::Ids.uuid?(requested_by)
    end

    def create(merchant_id:, currency:, gross:, method:, fee:, requested_by:)
      Merchants.lock_active!(@db, merchant_id)
      options = Options.new(@db, merchant_id:, currency:)
      instant = method == "INSTANT"
      refuse!(instant ? options.instant_blocked : options.blocked)
      check_amount!(options, gross, instant)
      check_fee!(instant ? InstantTerms.fee(gross) : 0, fee)
      yield
      options.claim.take(gross:, fee:, method:, requested_method: method, origin: "REQUEST", requested_by:,
                         stripe_account_id: options.destination.fetch(:stripe_account_id), **Bank.columns(options.bank))
    end

    def refuse!(code)
      raise Refused.new(code, MESSAGES.fetch(code)) if code
    end

    def check_amount!(options, gross, instant)
      raise Refused.new("balance_changed", "the balance no longer covers this amount") if gross > options.payable

      _, left = options.left_today if instant
      return unless instant && gross > [InstantTerms::MAXIMUM, left].min

      raise Refused.new("instant_amount_too_large", "that is more than can go out instantly at once or today")
    end

    def check_fee!(due, shown)
      raise Refused.new("fee_changed", "the fee is now #{due}; look at it again before you confirm") if due != shown
    end
  end
end
