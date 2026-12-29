# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    # Everything a person in the world can do, each through the same core
    # calls and Stripe requests as the real app. Used for history (inside
    # Timeline.at) and for live activity alike.
    class Actions
      include Banking
      include PayingOut
      include Prepaying
      include Saving
      include Subscribing

      CURRENCY = "USD"
      ACTOR = "demo"
      DECLINES = %w[pm_card_chargeDeclined pm_card_chargeDeclinedInsufficientFunds pm_card_chargeDeclinedIncorrectCvc].freeze

      # What a purchase left behind: enough to refund or dispute it later.
      Sale = Data.define(:shop, :buyer, :item, :order_id, :amount, :status, :paid_by, :charge_id)

      attr_reader :db, :admin, :stripe, :world, :counter

      def initialize(db:, admin:, stripe:, world:)
        @db = db
        @admin = admin
        @stripe = stripe
        @world = world
        @counter = Counter.new(self)
      end

      # ---- people ----------------------------------------------------------

      # Signing in with a one-time code creates the account, as in the app.
      def join(buyer)
        code = BuyerAccounts.start_sign_in(db, email: buyer.email)
        buyer_id = BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
        wallet_id = Wallet.open(db, owner_id: buyer_id, currency: CURRENCY)
        world.remember_buyer(buyer, "buyer_id" => buyer_id, "wallet_id" => wallet_id, "cards" => [])
        identify(buyer, buyer_id)
        buyer.cards.each { |card| save_card(buyer, card) }
      end

      def save_card(buyer, card)
        buyer_id = id_of(buyer)
        customer = world.buyer(buyer)["customer_id"] || open_customer(buyer)
        method = stripe.post("payment_methods/#{card}/attach", { customer: }, key: "demo-attach-#{SecureRandom.uuid}")
        face = method.fetch("card").slice("brand", "last4", "exp_month", "exp_year").transform_keys(&:to_sym)
        SavedPaymentMethods.record(db, buyer_id:, stripe_payment_method_id: method.fetch("id"), **face)
        world.remember_buyer(buyer, "cards" => world.buyer(buyer).fetch("cards") + [method.fetch("id")])
      end

      def balance(buyer) = Wallet.balance(db, wallet_of(buyer)).amount_minor

      def top_up(buyer, amount, card: default_card(buyer))
        started = Topups.start(db, actor: ACTOR, key: key, wallet_id: wallet_of(buyer), amount: usd(amount),
                                   stripe_payment_method_id: card)
        charge(started.fetch("payment_attempt")).fetch("status") == "CAPTURED"
      end

      def send_money(from, to, amount)
        Wallet.transfer(db, actor: ACTOR, key: key, from_wallet_id: wallet_of(from), to_wallet_id: wallet_of(to),
                            amount: usd(amount))
      end

      # Asks people ({ buyer => amount }) for money and returns { buyer => request id }.
      def ask(from, shares, note: "", own_share: 0, order_id: nil)
        total = usd(own_share + shares.values.sum)
        id = MoneyRequests.create(db, actor: ACTOR, key: key, requester_id: id_of(from), total:, own_share:, note:, order_id:,
                                      shares: shares.map { |buyer, amount| { email: buyer.email, amount_minor: amount } })
        requests = db[MoneyRequests::REQUESTS].where(ask_id: id).select_hash(:payer_email, :id)
        shares.to_h { |buyer, _| [buyer, requests.fetch(buyer.email)] }
      end

      def pay_request(buyer, request_id)
        MoneyRequests.pay(db, actor: ACTOR, key: key, request_id:, buyer_id: id_of(buyer))
      end

      # ---- purchases -------------------------------------------------------

      def order(shop, item, amount, intent: "CAPTURE")
        Orders.create(db, actor: ACTOR, key: key, merchant_id: world.shop(shop).fetch("merchant_id"), intent:,
                          amount: usd(amount), merchant_reference: item).fetch("id")
      end

      # Puts something on sale at an address of its own.
      def open_link(link)
        merchant_id = world.shop(link.shop).fetch("merchant_id")
        price = { pricing: "FIXED", amount: link.amount }
        price = { pricing: "OPEN", minimum: 100, suggested: link.suggested } unless link.amount
        id = PaymentLinks.create(db, actor: ACTOR, key: key, merchant_id:, title: link.title, description: link.description,
                                     currency: CURRENCY, quantity: link.quantity, **price)
        world.remember_link(link, "code" => PaymentLinks.find!(db, merchant_id:, id:)[:code])
      end

      # The order for one sale of it, or nil once it has sold out.
      def order_from(link, amount)
        PaymentLinks.open_order(db, actor: ACTOR, key: key, code: world.link(link).fetch("code"), amount:).fetch("id")
      rescue Orders::SoldOut
        nil
      end

      # Puts one of the shop's codes on the order if any works for this buyer (nil: a guest). Returns what is left to pay.
      def use_code(shop, order_id, buyer, amount)
        Catalog::CODES.fetch(shop.slug, []).each do |_, terms, _|
          return Discounts.apply(db, order_id:, code: terms.fetch(:code), buyer_id: buyer && id_of(buyer))[:amount]
        rescue Discounts::Refused
          next
        end
        amount
      end

      # Pays an order from the wallet, a card or both, after what the buyer paid the shop ahead, and says how it went.
      def pay(shop, buyer, item, order_id, amount, from_wallet:, card: default_card(buyer), prepaid: true)
        facts = { shop:, buyer:, item:, order_id:, amount: }
        due = prepaid ? use_prepaid(shop, buyer, order_id, amount) : amount
        return pay_from_prepaid(**facts) if due.zero?

        from_wallet = from_wallet == amount ? due : [from_wallet, due - Customer::SMALLEST_CARD_PAYMENT].min.clamp(0..)
        by_card = due - from_wallet
        return pay_from_balance(due:, **facts) if by_card.zero?
        return pay_by_card(card, due:, **facts) if from_wallet.zero?

        FundingPlans.approve(db, actor: ACTOR, key: key, order_id:, buyer_id: id_of(buyer), wallet_id: wallet_of(buyer),
                                 wallet_amount: from_wallet, stripe_payment_method_id: card, card_amount: by_card)
        attempt = charge(FundingPlans.execute(db, actor: ACTOR, key: key, order_id:).fetch("payment_attempt"))
        sale(facts, by_card, attempt)
      end

      # Reserves the money on the card now; the shop takes it when the work is done.
      def authorize(shop, buyer, item, order_id, amount)
        customer_id = world.buyer(buyer)["customer_id"]
        attempt = Payments::CardPayments.start(db, actor: ACTOR, key: key, order_id:, payment_method_id: default_card(buyer),
                                                   customer_id:, buyer_id: id_of(buyer))
        sale({ shop:, buyer:, item:, order_id:, amount: }, amount, charge(attempt))
      end

      # Pays by card without an account.
      def pay_as_guest(shop, item, order_id, amount, card)
        attempt = Payments::CardPayments.start(db, actor: ACTOR, key: key, order_id:, payment_method_id: card)
        sale({ shop:, buyer: Catalog::GUEST, item:, order_id:, amount: }, amount, charge(attempt))
      end

      def capture(sale)
        attempt = Payments::CardPayments.request_capture(db, actor: ACTOR, key: key, order_id: sale.order_id)
        apply(attempt,
              stripe.post("payment_intents/#{attempt['payment_intent_id']}/capture", {}, key: "#{attempt['attempt_id']}:capture"))
      end

      def cancel(sale)
        attempt = Payments::CardPayments.request_void(db, actor: ACTOR, key: key, order_id: sale.order_id)
        apply(attempt,
              stripe.post("payment_intents/#{attempt['payment_intent_id']}/cancel", {}, key: "#{attempt['attempt_id']}:cancel"))
      end

      def refund(sale, amount, reason)
        blocker = ->(payment_ids) { Disputes.refund_blocker(db, payment_ids) }
        refunds = Refunds.create_for_order(db, actor: ACTOR, key: key, order_id: sale.order_id, amount: usd(amount), reason:,
                                               dispute_check: blocker)
        refunds.select { |r| r["status"] == "PENDING" }.each { |r| return_to_card(r) }
      end

      # ---- disputes --------------------------------------------------------

      def dispute(sale, reason)
        opened = stripe.control("charges/#{sale.charge_id}/dispute", { reason: })
        Disputes.apply_stripe_dispute(db, dispute: opened)
      end

      def draft_evidence(dispute, evidence)
        Disputes.save_evidence(db, actor: "merchant", key: key, dispute_id: dispute.fetch("dispute_id"), evidence:)
      end

      def answer_dispute(dispute, evidence)
        id = dispute.fetch("dispute_id")
        draft_evidence(dispute, evidence)
        sent = stripe.post("disputes/#{dispute.fetch('stripe_dispute_id')}", { evidence:, submit: true },
                           key: "#{id}:evidence:submit")
        Disputes.record_submission(db, dispute_id: id, actor: "merchant", dispute: sent)
      end

      def accept_dispute(dispute)
        id = dispute.fetch("dispute_id")
        closed = stripe.post("disputes/#{dispute.fetch('stripe_dispute_id')}/close", {}, key: "#{id}:close")
        Disputes.record_acceptance(db, dispute_id: id, actor: "merchant", reason: "Refunding is fairer here", dispute: closed)
      end

      def decide_dispute(dispute, outcome)
        decided = stripe.control("disputes/#{dispute.fetch('stripe_dispute_id')}/resolve", { outcome: })
        Disputes.apply_stripe_dispute(db, dispute: decided)
      end

      def usd(amount_minor) = Jwallet::Shared::Money.new(amount_minor:, currency: CURRENCY)
      def id_of(buyer) = world.buyer(buyer).fetch("buyer_id")
      def wallet_of(buyer) = world.buyer(buyer).fetch("wallet_id")
      def default_card(buyer) = world.buyer(buyer).fetch("cards").first

      private

      def key = SecureRandom.uuid

      # One tap, using whatever reward the buyer has at this shop. due is what prepaid money left to pay.
      def pay_from_balance(order_id:, buyer:, due:, **facts)
        reward = [reward_for(order_id, buyer), due].min
        Payments.pay_with_wallet(db, actor: ACTOR, key: key, order_id:, wallet_id: wallet_of(buyer), reward:)
        sale({ order_id:, buyer:, **facts }, 0, nil)
      end

      # The same with a card, which still has to be charged something.
      def pay_by_card(card, order_id:, buyer:, amount:, due:, **facts)
        reward = [reward_for(order_id, buyer), due - Payments::CardPayments::MINIMUM].min.clamp(0..)
        attempt = Payments::CardPayments.start(db, actor: ACTOR, key: key, order_id:, payment_method_id: card, reward:,
                                                   customer_id: world.buyer(buyer)["customer_id"], buyer_id: id_of(buyer))
        sale({ order_id:, buyer:, amount:, **facts }, amount, charge(attempt))
      end

      def reward_for(order_id, buyer) = Rewards.for_order(db, order_id:, buyer_id: id_of(buyer))&.fetch("usable").to_i

      def identify(buyer, buyer_id)
        return if buyer.tier == "UNVERIFIED"

        Identity.submit_profile(db, actor: ACTOR, key: key, buyer_id:, first_name: buyer.first_name, last_name: buyer.last_name,
                                    country: buyer.country)
        Identity.verify_for_test(db, actor: ACTOR, key: key, buyer_id:) if buyer.verified?
      end

      def open_customer(buyer)
        setup = SavedPaymentMethods.setup(db, buyer_id: id_of(buyer))
        customer = stripe.post("customers", { email: buyer.email, metadata: { jwallet_buyer_id: setup["buyer_id"] } },
                               key: setup["customer_idempotency_key"])
        SavedPaymentMethods.record_customer(db, buyer_id: setup["buyer_id"], stripe_customer_id: customer.fetch("id"))
        world.remember_buyer(buyer, "customer_id" => customer.fetch("id"))
        customer.fetch("id")
      end

      # Charges the card or bank account and tells core what Stripe said, like PaymentWorkflow.
      def charge(attempt)
        id = attempt.fetch("attempt_id")
        params = {
          amount: attempt["amount_minor"], currency: "usd", capture_method: attempt["capture_method"], confirm: true,
          payment_method: attempt["stripe_payment_method_id"], payment_method_types: [attempt.fetch("payment_type", "card")],
          customer: attempt["stripe_customer_id"],
          metadata: { jwallet_attempt_id: id, jwallet_order_id: attempt["order_id"], jwallet_kind: attempt["kind"].downcase }
        }
        apply(attempt, stripe.post("payment_intents", params, key: "#{id}:create", declined_ok: true))
      end

      def apply(attempt, intent)
        applied = Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt.fetch("attempt_id"), payment_intent: intent,
                                                                  source: "api")
        applied.merge("charge_id" => intent["latest_charge"])
      end

      def sale(facts, by_card, attempt)
        method = by_card.zero? ? "wallet" : { facts[:amount] => "card" }.fetch(by_card, "split")
        Sale.new(**facts, paid_by: method, charge_id: attempt&.fetch("charge_id"),
                          status: attempt ? attempt.fetch("status") : Orders.find!(db, facts[:order_id])[:status])
      end

      def return_to_card(refund)
        intent = db[Payments::TABLE].where(id: refund.fetch("payment_id")).get(:stripe_payment_intent_id)
        done = stripe.post("refunds", { payment_intent: intent, amount: refund.fetch("amount_minor"),
                                        metadata: { jwallet_refund_id: refund.fetch("id") } },
                           key: "refund-#{refund.fetch('id')}")
        Refunds.attach_stripe_refund(db, refund_id: refund.fetch("id"), stripe_refund_id: done.fetch("id"))
        Refunds.complete_card_refund(db, refund_id: refund.fetch("id"), stripe_refund_id: done.fetch("id"))
      end
    end
  end
end
