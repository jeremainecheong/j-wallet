# frozen_string_literal: true

module BankTopups
  # How much of a bank top-up is usable before the bank has paid, and whether
  # an account may be debited at all.
  #
  # An advance is our own money at risk, so it goes to buyers whose identity
  # is verified, small at first and larger once a bank top-up has arrived. It
  # counts everything already ahead, both from this buyer and from this bank
  # account under anybody's name. One bounce and there is none for a while.
  class Policy
    FIRST_LIMIT = 100_00
    TRUSTED_LIMIT = 500_00
    COOL_OFF = "90 days"
    # Answers after which the bank must not be asked again.
    FINAL_CODES = %w[account_closed no_account debit_not_authorized bank_account_restricted incorrect_account_details
                     customer_initiated fraudulent].freeze

    def self.final?(code) = FINAL_CODES.include?(code.to_s)

    def initialize(db, wallet)
      @db = db
      @wallet = wallet
    end

    # {instant_left:, instant_limit:}: what a top-up from this account would
    # make usable at once, and the most that can be ahead at one time.
    def instant(bank_account_id)
      record = record(bank_account_id)
      limit = limit(record)
      { instant_left: (limit - record[:all_ahead]).clamp(0, limit), instant_limit: limit }
    end

    def check_usable!(account)
      if account[:status] == "BLOCKED"
        raise Identity::LimitExceeded.new("bank_account_blocked",
                                          "Your bank refuses payments from this account. Link another one")
      end
      return unless Wallet::Owed.amount(@db, @wallet[:id]).positive?

      raise Identity::LimitExceeded.new("money_owed", "Pay back what you owe with a card first. Then bank top-ups work again")
    end

    private

    def limit(record)
      return 0 unless Identity.policy(@db, @wallet[:owner_id]).tier == "VERIFIED"
      return 0 if record[:returns].positive? || Wallet::Owed.amount(@db, @wallet[:id]).positive?

      record[:cleared].positive? ? TRUSTED_LIMIT : FIRST_LIMIT
    end

    # The bank top-ups of this wallet and of this account, in one row.
    def record(bank_account_id)
      mine = Sequel.expr(wallet_id: @wallet[:id])
      ahead = Sequel.expr(status: "PENDING")
      row = @db[TABLE].where(method: "BANK").where(mine | { bank_account_id: same_account(bank_account_id) })
                      .select(sum(:advanced, ahead).as(:all_ahead), count(mine & { status: "SUCCEEDED" }).as(:cleared),
                              count(Sequel.lit("returned_at > now() - ?::INTERVAL", COOL_OFF)).as(:returns))
                      .first
      row.transform_values(&:to_i)
    end

    # Every link to the same account at the bank, whoever made it.
    def same_account(bank_account_id)
      @db[ACCOUNTS].where(fingerprint: @db[ACCOUNTS].where(id: bank_account_id).select(:fingerprint)).select(:id)
    end

    def sum(column, condition) = Sequel.function(:sum, column).filter(condition)
    def count(condition) = Sequel.function(:count).*.filter(condition)
  end
end
