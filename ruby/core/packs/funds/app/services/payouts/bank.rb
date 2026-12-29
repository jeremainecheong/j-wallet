# frozen_string_literal: true

module Payouts
  # What a shop's bank details mean for its payouts. bank is the Hash from
  # Merchants.payout_destination, or nil when Stripe has not told us yet.
  #
  # Whoever gets into a shop's account would change its bank first and pay
  # out second. So after a change nothing leaves for a day, long enough for
  # the owners to see the email about it, and instant payouts wait until a
  # regular one has reached the new account.
  module Bank
    PAUSE_AFTER_CHANGE = 24 * 60 * 60

    module_function

    # Until when payouts wait, or nil when they may go.
    def paused_until(bank)
      changed_at = bank && bank[:changed_at] or return nil
      ends = changed_at + PAUSE_AFTER_CHANGE
      ends if ends > Time.now
    end

    # Whether a regular payout has landed in this account.
    def proven?(db, merchant_id, bank)
      db[PAYOUTS].where(merchant_id:, status: "PAID", method: "STANDARD").where { created_at >= bank[:since] }.any?
    end

    # The payout's own copy, so the shop sees where each one went.
    def columns(bank)
      return {} unless bank

      { bank_account_id: bank[:id], bank_name: bank[:name], bank_last4: bank[:last4] }
    end
  end
end
