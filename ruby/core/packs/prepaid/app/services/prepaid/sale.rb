# frozen_string_literal: true

module Prepaid
  # The credit an order sold, and what happens to it when that order is paid,
  # refunded or disputed. Nothing happens for an order that sold none.
  class Sale
    def self.cancel!(db, credit, amount, **reference)
      return if amount.zero?

      db[CREDITS].where(id: credit[:id]).update(balance: Sequel[:balance] - amount)
      post(db, credit, "prepaid_cancelled", -amount, **reference)
    end

    # Moves money between the shop and its prepaid account; amount is what the account gains.
    def self.post(db, credit, kind, amount, reference_type:, reference_id:)
      merchant_id, currency = credit.values_at(:merchant_id, :currency)
      Ledger.post(db, kind:, reference_type:, reference_id:, currency:,
                      entries: [[Funds.merchant_pending_account(db, merchant_id, currency), -amount],
                                [Prepaid.account(db, merchant_id, currency), amount]])
    end

    def initialize(db, order_id)
      Jwallet::Shared::Db.require_transaction!(db)
      @db = db
      @credit = db[CREDITS].where(order_id:).for_update.first
    end

    def activate!
      return unless @credit && @credit[:status] == "WAITING"

      change(status: "ACTIVE", balance: @credit[:value], activated_at: Sequel::CURRENT_TIMESTAMP)
      Sale.post(@db, @credit, "prepaid_sold", @credit[:value], reference_type: "orders.order", reference_id: @credit[:order_id])
    end

    # The most of what was paid that can be refunded now, or nil when nothing was sold.
    def refundable = @credit && (%w[ACTIVE FROZEN].include?(@credit[:status]) ? Prepaid.refundable(@credit) : 0)

    # A refund returns amount of what was paid: takes its share of the credit
    # with it, all of it when nothing refundable is left. Returns what it took.
    def refund!(amount, refund_id:)
      return 0 unless @credit

      cut = amount == refundable ? @credit[:balance] : (amount * @credit[:value]).ceildiv(@credit[:paid])
      # A sale paid part by balance and part by card is refunded in two steps, each rounded up.
      cut = [cut, @credit[:balance]].min
      Sale.cancel!(@db, @credit, cut, reference_type: "payments.refund", reference_id: refund_id)
      cut
    end

    # That refund did not go through after all.
    def restore!(cut, refund_id:)
      return unless @credit && cut.positive? && @credit[:status] != "CANCELLED"

      change(balance: Sequel[:balance] + cut)
      Sale.post(@db, @credit, "prepaid_restored", cut, reference_type: "payments.refund", reference_id: refund_id)
    end

    # The payment that bought it is disputed or being looked into, and how that ended.
    def freeze! = move("ACTIVE", "FROZEN")
    def unfreeze! = move("FROZEN", "ACTIVE")

    def charge_back!(dispute_id:)
      return unless @credit && @credit[:status] != "CANCELLED"

      Sale.cancel!(@db, @credit, @credit[:balance], reference_type: "dispute", reference_id: dispute_id)
      change(status: "CANCELLED")
    end

    private

    def move(from, to)
      change(status: to) if @credit && @credit[:status] == from
    end

    def change(**values) = @db[CREDITS].where(id: @credit[:id]).update(values)
  end
end
