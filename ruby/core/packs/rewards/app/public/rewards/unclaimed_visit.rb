# frozen_string_literal: true

module Rewards
  # A visit by someone without an account. Nothing is earned or set aside until
  # they claim it (Claims).
  class UnclaimedVisit
    def initialize(db, merchant_id:, program:, prepaid: 0)
      @db = db
      @merchant_id = merchant_id
      @program = program
      @prepaid = prepaid
    end

    def record!(payment_id:, paid:, fee_saved:)
      paid += @prepaid
      return unless Terms.earns?(@program, paid)

      @db[VISITS].insert(payment_id:, merchant_id: @merchant_id, program_id: @program[:id], number: 0, paid:, fee_saved:,
                         claim_until: Sequel.lit("now() + ?::INTERVAL", "#{CLAIM_DAYS} days"))
      nil
    end
  end
end
