# frozen_string_literal: true

module Jwallet
  module Demo
    # What a shop and its bank do about payouts (part of Actions).
    module PayingOut
      # Returns the payout on its way to the bank, or nil when there was too little to send.
      def pay_out(shop, minimum: 25_00)
        payout = Payouts.create(db, actor: Actions::ACTOR, key: key, merchant_id: world.shop(shop).fetch("merchant_id"),
                                    currency: Actions::CURRENCY, minimum:)
        send_to_bank(payout) if payout["payout_id"]
      end

      # The owner asks for a share of what is ready, rounded down to ten
      # dollars. refused: the bank turns the instant one down, and it goes the
      # usual way for free.
      def ask_for_payout(shop, share:, method:, refused: false)
        merchant_id, owner_id = world.shop(shop).values_at("merchant_id", "owner_id")
        options = Payouts.options(db, merchant_id:, currency: Actions::CURRENCY)
        gross = options["payable_minor"]
        gross = (gross * share).floor(-3) if share < 1
        return if options["blocked"] || gross < 20_00

        fee = method == "INSTANT" ? Payouts::InstantTerms.fee(gross) : 0
        payout = Payouts.request(db, actor: Actions::ACTOR, key: key, merchant_id:, currency: Actions::CURRENCY,
                                     gross:, method:, fee:, requested_by: owner_id)
        return send_to_bank(payout) unless refused

        transfer(payout)
        to_bank(Payouts.downgrade(db, payout_id: payout.fetch("payout_id"), failure_code: "could_not_process"))
      end

      def land(payout)
        Payouts.mark_paid(db, payout_id: payout.fetch("payout_id"), stripe_payout_id: payout.fetch("stripe_payout_id"))
      end

      # The bank sends the money back: undo the transfer and return it to the balance.
      def bounce(payout, code)
        id = payout.fetch("payout_id")
        stripe.control("payouts/#{payout.fetch('stripe_payout_id')}/fail", { failure_code: code })
        Payouts.mark_failed(db, payout_id: id, failure_code: code)
        reversal = stripe.post("transfers/#{payout.fetch('stripe_transfer_id')}/reversals",
                               { amount: payout.fetch("amount_minor"), metadata: { jwallet_payout_id: id } },
                               key: "payout:#{id}:reversal")
        Payouts.release(db, payout_id: id, stripe_reversal_id: reversal.fetch("id"))
      end

      private

      def send_to_bank(payout)
        transfer(payout)
        to_bank(payout)
      end

      def transfer(payout)
        id = payout.fetch("payout_id")
        moved = stripe.post("transfers", { **payout_body(payout), destination: payout["stripe_account_id"], transfer_group: id },
                            key: "payout:#{id}:transfer")
        Payouts.record_transfer(db, payout_id: id, stripe_transfer_id: moved.fetch("id"))
      end

      def to_bank(payout)
        id = payout.fetch("payout_id")
        speed = payout["method"] == "INSTANT" ? { method: "instant" } : {}
        sent = stripe.post("payouts", { **payout_body(payout), statement_descriptor: "J-WALLET PAYOUT", **speed },
                           key: ["payout:#{id}:payout", *speed.values].join(":"), account: payout["stripe_account_id"])
        Payouts.record_payout_sent(db, payout_id: id, stripe_payout_id: sent.fetch("id"),
                                       estimated_arrival: Time.at(sent.fetch("arrival_date")))
      end

      def payout_body(payout)
        { amount: payout["amount_minor"], currency: "usd", metadata: { jwallet_payout_id: payout["payout_id"] } }
      end
    end
  end
end
