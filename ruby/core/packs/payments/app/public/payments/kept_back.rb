# frozen_string_literal: true

module Payments
  # The shop's money from a payment that somebody has to look at first (see
  # Risk): it is kept back when the payment goes through and given back once
  # the payment turned out fine. Everything here runs in the transaction of
  # whatever happened to the payment.
  module KeptBack
    REFERENCE = "risk.review"
    # Shown to the shop next to the amount.
    REASON = "Payment being checked"

    module_function

    # The order's payment went through. Keeps back what the shop got for it.
    def paid(db, order_id)
      review = Risk::Reviews.for_order(db, order_id, status: "WAITING") or return
      # A reward used with a card is a payment beside it, and not what anyone has to look at.
      payments = db.from(CAPTURED).where(order_id:, status: "SUCCEEDED").order(:created_at, :id).all
                   .partition { it[:method] != "REWARD" }.flatten
      net = payments.sum { it[:amount] - it[:fee] }
      return unless net.positive?

      hold = Funds.hold!(db, merchant_id: review[:merchant_id], currency: review[:currency], amount_minor: net, reason: REASON,
                             reference_type: REFERENCE, reference_id: review[:id], uncleared: true)
      Risk::Reviews.open!(db, review[:id], hold_id: hold.fetch("hold_id"), reference_id: payments.first[:id],
                                           amount: payments.sum { it[:amount] })
      # Prepaid money is as good as cash, so a doubtful card must not buy any.
      Prepaid.sale(db, order_id).freeze!
    end

    # The card was not charged, so there is nothing to look at.
    def not_paid(db, attempt)
      Risk.declined(attempt[:funding_plan_id] || attempt[:id]) if attempt[:status] == "DECLINED"
      return unless attempt[:order_id] && (review = Risk::Reviews.for_order(db, attempt[:order_id], status: "WAITING"))

      Risk::Reviews.close!(db, review[:id], "The card was not charged")
    end

    # Something else settled the matter: the money went back to the buyer, or
    # their bank is asking for it. Nobody needs to decide any more.
    def overtaken(db, order_id, note)
      review = Risk::Reviews.for_order(db, order_id, status: "OPEN") or return
      give_back(db, review)
      Risk::Reviews.close!(db, review[:id], note)
    end

    def give_back(db, review)
      Funds.release_hold!(db, hold_id: review[:hold_id]) if review[:hold_id]
      Prepaid.sale(db, review[:subject].delete_prefix("payment:")).unfreeze!
    end
  end
end
