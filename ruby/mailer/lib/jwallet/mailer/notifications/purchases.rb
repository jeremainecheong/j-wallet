# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # What someone who paid a shop is told.
      module Purchases
        HANDLERS = {
          "order.completed" => :receipt,
          "refund.succeeded" => :refund
        }.freeze

        # How an order was paid: one row, or more when it was split or a reward
        # was used with a card.
        # The buyer is whoever owns the wallet, or started the card payment; a
        # guest has no account, only the address they left for the receipt.
        PAYMENT_LEGS = <<~SQL
          SELECT p.id, p.method, p.amount - p.reward_amount AS amount, p.reward_amount, c.brand, c.last4, COALESCE(w.owner_id, a.buyer_id, p.buyer_id) AS buyer_id,
                 COALESCE(a.receipt_email, p.receipt_email) AS receipt_email
            FROM payments.payments p
            LEFT JOIN payments.payment_attempts a ON a.id = p.payment_attempt_id
            LEFT JOIN wallet.wallets w ON w.id = p.wallet_id
            LEFT JOIN identity.saved_payment_methods c ON c.stripe_payment_method_id = a.stripe_payment_method_id
           WHERE p.order_id = ? AND p.status = 'SUCCEEDED'
           ORDER BY p.method = 'PREPAID', p.method DESC
        SQL

        private

        def receipt(payload, _at)
          order = order(payload.fetch("order").fetch("id"))
          legs = payment_legs(order[:id])
          reward = legs.sum { it[:reward_amount] }
          sent = to_payer(legs, "receipt", "receipt/#{order[:id]}",
                          merchant: order[:merchant], merchant_reference: order[:merchant_reference], order_id: order[:id],
                          amount_minor: order[:amount] - reward, reward_minor: reward, currency: order[:currency],
                          paid_at: order[:completed_at].utc.iso8601, **tax_on(order), **pickup(order[:id]),
                          payments: legs.map { paid_with(it) })
          [sent, *(gift_card(order, legs) if order[:prepaid_kind] == "GIFT_CARD")]
        end

        # An order placed ahead also says its number and where to follow it.
        def pickup(order_id)
          ahead = @db[Sequel[:orders][:store_orders]].where(order_id:).select(:number, :code).first
          ahead ? { pickup_number: ahead[:number], pickup_code: ahead[:code] } : {}
        end

        def paid_with(leg)
          { method: leg[:method], amount_minor: leg[:amount], brand: leg[:brand], last4: leg[:last4] }
        end

        def refund(payload, at)
          order = order(payload.fetch("order_id"))
          legs = payment_legs(order[:id])
          leg = legs.find { it[:id] == payload["payment_id"] } or return

          to_payer(legs, "refund", "refund/#{payload.fetch('refund_id')}",
                   merchant: order[:merchant], order_id: order[:id], method: leg[:method], brand: leg[:brand],
                   last4: leg[:last4], refunded_at: at, currency: payload.fetch("currency"),
                   amount_minor: payload.fetch("amount_minor") - payload["reward_minor"].to_i,
                   reward_minor: payload["reward_minor"].to_i)
        end

        def to_payer(legs, template, dedupe_key, secrets: {}, **data)
          buyer_id = legs.filter_map { it[:buyer_id] }.first
          return to_buyer(buyer_id, template, dedupe_key, secrets:, **data) if buyer_id

          email = legs.filter_map { it[:receipt_email] }.first or return
          Queue.enqueue(@db, template:, to: email, dedupe_key:, secrets:, data: { **data, guest: true })
        end

        def order(id)
          @db[Sequel[:orders][:orders].as(:o)].join(Sequel[:onboarding][:merchants].as(:m), { id: Sequel[:o][:merchant_id] })
                                              .where(Sequel[:o][:id] => id)
                                              .select(Sequel[:o][:id], :amount, :currency, :merchant_reference, :completed_at,
                                                      :prepaid_kind,
                                                      Sequel[:m][:name].as(:merchant), Sequel[:m][:tax_number]).first!
        end

        # The tax inside an order, by rate, with the number the shop prints beside it.
        def tax_on(order)
          taxes = @db[Sequel[:orders][:order_lines]].where(order_id: order[:id]).exclude(tax: 0).group(:tax_name, :tax_ppm)
                                                    .order(:tax_name, :tax_ppm)
                                                    .select(:tax_name, :tax_ppm, Sequel.function(:sum, :tax).as(:amount)).all
          return {} if taxes.empty?

          { tax_number: order[:tax_number],
            taxes: taxes.map { { name: it[:tax_name], percent_ppm: it[:tax_ppm], amount_minor: it[:amount].to_i } } }
        end

        def payment_legs(order_id) = @db.fetch(PAYMENT_LEGS, order_id).all
      end
    end
  end
end
