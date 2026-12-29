# frozen_string_literal: true

module Disputes
  # Books a dispute's money from what Stripe's dispute object shows, each
  # effect once (cases.dispute_movements is unique per dispute and kind):
  #
  #   withdrawn   HOLD        merchant funds -> merchant held        (Funds.hold!)
  #               WITHDRAWAL  disputes_outstanding -A, stripe_available +A
  #               FEE         merchant pending -F, stripe_available +F
  #   reinstated  REINSTATEMENT stripe_available -A, disputes_outstanding +A
  #   won         HOLD_RELEASE merchant held -> merchant funds       (Funds.release_hold!)
  #   lost        LOSS        merchant held -> disputes_outstanding  (Funds.consume_hold!)
  #
  # What the customer earned with the disputed payment is off while the shop's
  # money is held, and theirs again if the shop wins.
  #
  # Platform stripe_* accounts are negative by what Stripe holds for us, so
  # money Stripe takes back is a credit to them. disputes_outstanding nets to
  # zero once a dispute closes. When core cannot match the dispute to a
  # merchant, the platform bears it: the fee and the loss come from
  # dispute_losses instead of the merchant. A top-up is such a payment; what
  # was lost is then asked back from the wallet it went to.
  class Effects
    def initialize(db)
      @db = db
    end

    def apply(row, object)
      @row = row
      @currency = row[:currency]
      withdrawal = object.withdrawal
      return unless withdrawal

      hold_id = hold!
      book("WITHDRAWAL", row[:amount]) { move("disputes_outstanding", "stripe_available", row[:amount]) }
      fee = Integer(withdrawal.fetch("fee", 0))
      book("FEE", fee) { [[merchant_or_platform_source, -fee], [platform("stripe_available"), fee]] } if fee.positive?
      reinstate! if object.reinstatement
      close!(hold_id)
      settle_prepaid
    end

    private

    # Prepaid money bought with a disputed payment waits for the outcome, and
    # is gone when the payment is.
    def settle_prepaid
      payment = Payments::CardPayments.card_payment_for_intent(@db, @row[:stripe_payment_intent_id]) if @row[:payment_id]
      return unless payment && payment["order_id"]

      sale = Prepaid.sale(@db, payment["order_id"])
      case @row[:status]
      when "LOST" then sale.charge_back!(dispute_id: @row[:id])
      when "WON", "WARNING_CLOSED" then sale.unfreeze!
      else sale.freeze!
      end
    end

    def reinstate!
      amount = @row[:amount]
      book("REINSTATEMENT", amount) { move("stripe_available", "disputes_outstanding", amount) }
    end

    def close!(hold_id)
      case @row[:status]
      when "WON" then release!(hold_id)
      when "LOST" then lose!(hold_id)
      end
    end

    def hold!
      return unless @row[:merchant_id]

      existing = movement("HOLD")
      return existing[:hold_id] if existing
      # Lost while unmatched: the platform has borne it, and nothing would
      # ever release the merchant's money again.
      return if movement("LOSS")

      overtake_review
      reward = reward_visit
      hold = Funds.hold!(@db, merchant_id: @row[:merchant_id], currency: @currency, amount_minor: @row[:amount],
                              reason: "dispute", reference_type: "cases.dispute", reference_id: @row[:id], kind: "HOLD")
      insert("HOLD", @row[:amount], hold.fetch("journal_id"), hold_id: hold.fetch("hold_id"))
      reward&.disputed!(dispute_id: @row[:id], amount: @row[:amount])
      hold.fetch("hold_id")
    end

    # The bank is asking for the money now, so our own look at the payment is
    # over, and what was kept back for it is what the dispute keeps instead.
    def overtake_review
      order_id = @db[Payments::TABLE].where(id: @row[:payment_id]).get(:order_id) or return
      Payments::KeptBack.overtaken(@db, order_id, "Disputed by the card's owner")
      Risk.disputed(order_id) if @row[:reason] == "fraudulent"
    end

    def release!(hold_id)
      return unless hold_id && !movement("HOLD_RELEASE")

      reward = reward_visit
      insert("HOLD_RELEASE", @row[:amount], Funds.release_hold!(@db, hold_id:), hold_id:)
      reward&.dispute_won!(dispute_id: @row[:id])
    end

    def reward_visit
      order_id = @db[Payments::TABLE].where(id: @row[:payment_id]).get(:order_id)
      order_id && Rewards.return!(@db, order_id)
    end

    def lose!(hold_id)
      return if movement("LOSS")

      if hold_id
        outstanding = platform("disputes_outstanding")
        journal_id = Funds.consume_hold!(@db, hold_id:, to_ledger_account_id: outstanding, kind: "dispute_loss")
        insert("LOSS", @row[:amount], journal_id, hold_id:)
      else
        book("LOSS", @row[:amount]) { move("dispute_losses", "disputes_outstanding", @row[:amount]) }
        Payments::CardPayments.charged_back(@db, payment_intent_id: @row[:stripe_payment_intent_id],
                                                 amount_minor: @row[:amount], reason: @row[:reason])
      end
    end

    def book(kind, amount)
      return if movement(kind)

      journal_id = Ledger.post(@db, kind: "dispute_#{kind.downcase}", reference_type: REFERENCE_TYPE, reference_id: @row[:id],
                                    currency: @currency, entries: yield)
      insert(kind, amount, journal_id)
    end

    def insert(kind, amount, journal_id, hold_id: nil)
      @db[MOVEMENTS].insert(dispute_id: @row[:id], kind:, amount:, currency: @currency, journal_id:, hold_id:)
    end

    def movement(kind) = @db[MOVEMENTS].where(dispute_id: @row[:id], kind:).first

    def merchant_or_platform_source
      return platform("dispute_losses") unless @row[:merchant_id]

      Funds.merchant_pending_account(@db, @row[:merchant_id], @currency)
    end

    def platform(purpose) = Ledger.platform_account(@db, purpose, @currency)

    # Entries moving amount from one platform account to another.
    def move(from, to, amount) = [[platform(from), -amount], [platform(to), amount]]
  end
end
