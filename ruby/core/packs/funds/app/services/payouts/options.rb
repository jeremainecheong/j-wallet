# frozen_string_literal: true

module Payouts
  # What a shop could pay itself right now, and what stands in the way. The
  # dashboard shows it before the shop confirms, and Request checks the same
  # answer again inside the transaction that moves the money.
  #
  # `blocked` stops any payout and `instant_blocked` only an instant one:
  #   not_eligible     the business is not verified, or staff stopped payouts
  #   bank_changed     bank details changed less than a day ago
  #   in_progress      somebody's payout is still being sent
  #   nothing_to_pay   less than the minimum is free to go
  #   bank_unknown     Stripe has not told us about the bank account yet
  #   bank_unsupported the bank does not take instant payouts
  #   bank_new         no regular payout has reached this account yet
  #   open_disputes    too many buyers are asking for their money back
  #   daily_limit      today's instant payouts are used up
  #   switched_off     we have them off for this shop
  class Options
    # Disputed money is held already, but several at once means more may follow.
    MAX_OPEN_DISPUTES = 2

    attr_reader :destination, :claim

    def initialize(db, merchant_id:, currency:)
      @db = db
      @merchant_id = merchant_id
      @currency = currency
      @destination = Payouts.destination_lookup.call(db, merchant_id) || { eligible: false, reasons: ["no_connected_account"] }
      @claim = Claim.new(db, merchant_id:, currency:)
    end

    def to_h
      count, amount = left_today
      {
        "available_minor" => claim.unclaimed.total, "payable_minor" => payable, "currency" => @currency,
        "owed_minor" => Payouts.owed(@db, @merchant_id, @currency), "minimum_minor" => MINIMUM,
        "blocked" => blocked, "blocked_until" => Bank.paused_until(bank)&.utc&.iso8601, "bank" => bank_view,
        "instant_blocked" => instant_blocked, "instant_maximum_minor" => [payable, InstantTerms::MAXIMUM, amount].min,
        "instant_left_today" => count, "fee_bps" => InstantTerms::FEE_BPS, "fee_minimum_minor" => InstantTerms::FEE_MINIMUM,
        "schedule" => Schedule.of(@db, @merchant_id).to_h
      }
    end

    def payable = @payable ||= claim.payable
    def bank = destination[:bank]

    def blocked
      return @blocked if defined?(@blocked)

      @blocked = if !destination[:eligible] then "not_eligible"
                 elsif Bank.paused_until(bank) then "bank_changed"
                 elsif in_progress? then "in_progress"
                 elsif payable < MINIMUM then "nothing_to_pay"
                 end
    end

    def instant_blocked
      return @instant_blocked if defined?(@instant_blocked)

      @instant_blocked = blocked || switched_off || bank_problem || risk_problem
    end

    def left_today = @left_today ||= InstantTerms.left_today(@db, @merchant_id, @currency)

    private

    def switched_off = Features.use?("instant_payouts", @merchant_id) ? nil : "switched_off"

    def bank_problem
      if bank.nil? then "bank_unknown"
      elsif !bank[:instant] then "bank_unsupported"
      elsif !Bank.proven?(@db, @merchant_id, bank) then "bank_new"
      end
    end

    def risk_problem
      count, amount = left_today
      if open_disputes > MAX_OPEN_DISPUTES then "open_disputes"
      elsif count.zero? || amount < MINIMUM then "daily_limit"
      end
    end

    def open_disputes
      @db[Funds::HOLDS].where(merchant_id: @merchant_id, currency: @currency, status: "ACTIVE", reason: "dispute").count
    end

    # One at a time, whoever asks: two people pressing the button within a
    # moment of each other want one payout, not two. A standard payout is done
    # with once it has been sent; an instant one when it lands.
    def in_progress?
      sending = Sequel.|({ status: "PENDING" }, { status: "TRANSFERRED", method: "INSTANT" })
      @db[PAYOUTS].where(merchant_id: @merchant_id, currency: @currency, origin: "REQUEST").where(sending).any?
    end

    def bank_view
      bank && { "name" => bank[:name], "last4" => bank[:last4], "kind" => bank[:kind], "instant" => bank[:instant] }
    end
  end
end
