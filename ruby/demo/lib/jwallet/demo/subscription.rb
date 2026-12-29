# frozen_string_literal: true

module Jwallet
  module Demo
    # A shop on a paid plan: what the BillingChangePlan and BillingSync
    # workflows do between core and Stripe, step by step.
    class Subscription
      EXPAND = %w[default_payment_method customer.invoice_settings.default_payment_method latest_invoice].freeze
      RETURN_URL = "http://localhost:3000/dashboard/billing"

      def initialize(actions, shop)
        @db = actions.db
        @stripe = actions.stripe
        @world = actions.world
        @shop = shop
      end

      def start(plan_code)
        change = Billing.plan_change(@db, account_id:, plan_code:)
        customer = @stripe.post("customers", { name: change["name"], email: change["email"], metadata: })
        Billing.record_customer(@db, account_id:, stripe_customer_id: customer.fetch("id"))
        session = @stripe.post("checkout/sessions", {
                                 mode: "subscription", customer: customer.fetch("id"),
                                 success_url: RETURN_URL, cancel_url: RETURN_URL, subscription_data: { metadata: },
                                 line_items: [{ price: price(change.fetch("plan")), quantity: 1 }]
                               })
        Billing.record_checkout(@db, account_id:, checkout_session_id: session.fetch("id"))
        @stripe.control("checkout/#{session.fetch('id')}/complete", {})
        sync
      end

      # Reads the subscription and its invoices from Stripe and tells core.
      def sync
        subscription = @stripe.get("subscriptions/#{subscription_id}", { expand: EXPAND })
        Billing.apply_subscription(@db, snapshot: subscription_snapshot(subscription), observed_at:)
        @stripe.all("invoices", { subscription: subscription.fetch("id") }).reverse_each do |invoice|
          full = @stripe.get("invoices/#{invoice.fetch('id')}", { expand: ["payments"] })
          Billing.apply_invoice(@db, snapshot: invoice_snapshot(full), observed_at:)
        end
      end

      private

      def account_id = @world.shop(@shop).fetch("organisation_id")

      # Core forgets the checkout page once it knows the subscription it led to.
      def subscription_id
        refs = Billing.stripe_refs(@db, account_id)
        refs["stripe_subscription_id"] ||
          @stripe.get("checkout/sessions/#{refs.fetch('checkout_session_id')}").fetch("subscription")
      end

      def metadata = { jwallet_account_id: account_id }
      def observed_at = (Timeline.moment || Time.now).utc.iso8601(6)

      def price(plan)
        @stripe.post("prices", {
                       currency: plan["currency"].downcase, unit_amount: plan["monthly_price"], lookup_key: plan["lookup_key"],
                       recurring: { interval: "month" }, product_data: { name: "J-Wallet #{plan['name']}" }
                     }).fetch("id")
      end

      def subscription_snapshot(subscription)
        item = subscription.dig("items", "data", 0)
        customer = subscription["customer"]
        method = subscription["default_payment_method"] || customer.dig("invoice_settings", "default_payment_method")
        subscription.slice("id", "status", "cancel_at_period_end")
                    .merge(item.slice("current_period_start", "current_period_end"))
                    .merge("customer" => customer.fetch("id"), "account_id" => account_id, "card" => method&.dig("card"),
                           "price_lookup_key" => item.dig("price", "lookup_key"))
      end

      def invoice_snapshot(invoice)
        paid = invoice.dig("payments", "data").to_a.select { it["status"] == "paid" }
        { **invoice.slice("id", "status", "number", "amount_due", "amount_paid", "currency", "created", "customer"),
          "amount_charged" => paid.sum { it["amount_paid"] }, "payment_intent_id" => paid.first&.dig("payment", "payment_intent"),
          "description" => invoice["description"] || invoice.dig("lines", "data").max_by { it["amount"] }&.dig("description"),
          "hosted_url" => invoice["hosted_invoice_url"], "pdf_url" => invoice["invoice_pdf"],
          "next_attempt_at" => (invoice["next_payment_attempt"] if invoice["status"] == "open"),
          "paid_at" => invoice.dig("status_transitions", "paid_at") }
      end
    end
  end
end
