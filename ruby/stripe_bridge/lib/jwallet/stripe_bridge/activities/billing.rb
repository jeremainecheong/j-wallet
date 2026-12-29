# frozen_string_literal: true

require "time"
require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Stripe Billing: what J-Wallet's own merchants pay it. Core decides
      # what to charge; these activities carry it out on the platform account
      # and report subscriptions and invoices back as small snapshots.
      module Billing
        SUBSCRIPTION_EXPAND = %w[default_payment_method customer.invoice_settings.default_payment_method latest_invoice].freeze
        CHARGES = %w[payment_intent charge].freeze

        module_function

        def subscription_snapshot(subscription)
          item = subscription.fetch("items").fetch("data").first
          customer = subscription.fetch("customer")
          { "id" => subscription.fetch("id"), "customer" => id_of(customer),
            "account_id" => subscription.dig("metadata", "jwallet_account_id"), "status" => subscription.fetch("status"),
            "cancel_at_period_end" => subscription.fetch("cancel_at_period_end"),
            "price_lookup_key" => item.fetch("price")["lookup_key"],
            "current_period_start" => item.fetch("current_period_start"),
            "current_period_end" => item.fetch("current_period_end"),
            "card" => card(subscription["default_payment_method"] || default_card(customer)) }
        end

        # amount_charged is what arrived through Stripe, so what core books:
        # an invoice settled by credit or outside Stripe moves no money here.
        def invoice_snapshot(invoice)
          charges = (invoice.dig("payments", "data") || []).select do |payment|
            payment["status"] == "paid" && CHARGES.include?(payment.dig("payment", "type"))
          end
          { **invoice.slice("id", "status", "number", "amount_due", "amount_paid", "currency", "created"),
            "customer" => id_of(invoice.fetch("customer")), "amount_charged" => charges.sum { it.fetch("amount_paid") },
            "payment_intent_id" => charges.filter_map { id_of(it.dig("payment", "payment_intent")) }.first,
            "description" => invoice["description"] || main_line(invoice),
            "hosted_url" => invoice["hosted_invoice_url"], "pdf_url" => invoice["invoice_pdf"],
            "next_attempt_at" => (invoice["next_payment_attempt"] if invoice["status"] == "open"),
            "paid_at" => invoice.dig("status_transitions", "paid_at") }
        end

        # What most of the money is for: an upgrade's first line is the credit
        # for the old plan.
        def main_line(invoice)
          Array(invoice.dig("lines", "data")).max_by { |line| line["amount"] }&.dig("description")
        end

        def id_of(value) = value.is_a?(Hash) ? value.fetch("id") : value

        def default_card(customer) = customer.is_a?(Hash) ? customer.dig("invoice_settings", "default_payment_method") : nil

        def card(payment_method)
          payment_method["card"]&.slice("brand", "last4", "exp_month", "exp_year") if payment_method.is_a?(Hash)
        end
      end

      # Shared by the activities that answer with a subscription.
      class SubscriptionActivity < Base
        private

        # observed_at is taken before the read, so a snapshot never claims to
        # be newer than it is.
        def read(subscription_id)
          observed_at = Time.now.utc
          subscription = self.class.plain(
            stripe_call do |client, opts|
              client.v1.subscriptions.retrieve(subscription_id, { expand: Billing::SUBSCRIPTION_EXPAND }, opts)
            end
          )
          [subscription, observed_at]
        end

        def answer(subscription, observed_at)
          invoice = subscription["latest_invoice"]
          { "snapshot" => Billing.subscription_snapshot(subscription), "observed_at" => observed_at.iso8601(6),
            "invoice_id" => Billing.id_of(invoice),
            "draft_invoice_id" => (invoice["id"] if invoice.is_a?(Hash) && invoice["status"] == "draft") }
        end
      end

      # input: subscription_id. Returns {"snapshot", "observed_at",
      # "invoice_id" (the latest), "draft_invoice_id" (if it is still open to
      # changes)}.
      class RetrieveSubscription < SubscriptionActivity
        activity_name "StripeRetrieveSubscription"

        def execute(input) = answer(*read(fetch(input, :subscription_id)))
      end

      # input: subscription_id, change, price_id, idempotency_key, and for an
      # upgrade current_price_id when a downgrade was scheduled. Returns the
      # same as StripeRetrieveSubscription.
      #
      #   upgrade    the new price now, charging the difference; when the card
      #              is refused nothing changes and it fails with StripeCardError
      #   downgrade  the new price from the next invoice on
      #   cancel     ends with the paid period
      #   resume     keeps the current price and does not end
      class UpdateSubscription < SubscriptionActivity
        activity_name "StripeUpdateSubscription"

        UPGRADE = { cancel_at_period_end: false, proration_behavior: "always_invoice",
                    payment_behavior: "error_if_incomplete" }.freeze
        LATER = { cancel_at_period_end: false, proration_behavior: "none" }.freeze

        def execute(input)
          subscription_id = fetch(input, :subscription_id)
          key = fetch(input, :idempotency_key)
          item_id = read(subscription_id).first.fetch("items").fetch("data").first.fetch("id")
          # The difference is measured from the price on the subscription, so a
          # scheduled downgrade is undone first.
          if (current = optional(input, :current_price_id))
            update(subscription_id, "#{key}-restore", **LATER, items: [{ id: item_id, price: current }])
          end
          update(subscription_id, key, **params(input, item_id))
          answer(*read(subscription_id))
        end

        private

        def params(input, item_id)
          change = fetch(input, :change)
          return { cancel_at_period_end: true } if change == "cancel"

          { items: [{ id: item_id, price: fetch(input, :price_id) }] }.merge(change == "upgrade" ? UPGRADE : LATER)
        end

        def update(subscription_id, idempotency_key, **params)
          stripe_call(idempotency_key:) { |client, opts| client.v1.subscriptions.update(subscription_id, params, opts) }
        end
      end

      # Finds the plan's Price by its lookup key, or publishes it. input:
      # lookup_key, name, monthly_price, currency. Returns {"price_id"}.
      class EnsurePlanPrice < Base
        activity_name "StripeEnsurePlanPrice"

        def execute(input)
          price = find(fetch(input, :lookup_key)) || create(input)
          unless price.unit_amount == Integer(fetch(input, :monthly_price)) && price.currency.casecmp?(fetch(input, :currency))
            raise Temporalio::Error::ApplicationError.new(
              "#{price.lookup_key} costs #{price.unit_amount} #{price.currency} in Stripe, not #{fetch(input, :monthly_price)}",
              type: "StripeInvalidRequest", non_retryable: true
            )
          end

          { "price_id" => price.id }
        end

        private

        def find(lookup_key)
          stripe_call { |client, opts| client.v1.prices.list({ lookup_keys: [lookup_key], active: true }, opts) }.data.first
        end

        def create(input)
          key = fetch(input, :lookup_key)
          params = { currency: fetch(input, :currency).downcase, unit_amount: Integer(fetch(input, :monthly_price)),
                     lookup_key: key, recurring: { interval: "month" },
                     product_data: { name: "J-Wallet #{fetch(input, :name)}" } }
          stripe_call(idempotency_key: "jwallet-price-#{key}") { |client, opts| client.v1.prices.create(params, opts) }
        end
      end

      # input: account_id, name, email (may be nil). Returns {"customer_id"}.
      class CreateBillingCustomer < Base
        activity_name "StripeCreateBillingCustomer"

        def execute(input)
          account_id = fetch(input, :account_id)
          params = { name: optional(input, :name), email: optional(input, :email),
                     metadata: { jwallet_account_id: account_id } }.compact
          customer = stripe_call(idempotency_key: "jwallet-billing-customer-#{account_id}") do |client, opts|
            client.v1.customers.create(params, opts)
          end
          { "customer_id" => customer.id }
        end
      end

      # input: account_id, customer_id, price_id, success_url, cancel_url,
      # idempotency_key. Returns {"id", "url"}.
      class CreateCheckoutSession < Base
        activity_name "StripeCreateCheckoutSession"

        def execute(input)
          params = { mode: "subscription", customer: fetch(input, :customer_id),
                     line_items: [{ price: fetch(input, :price_id), quantity: 1 }],
                     success_url: fetch(input, :success_url), cancel_url: fetch(input, :cancel_url),
                     subscription_data: { metadata: { jwallet_account_id: fetch(input, :account_id) } } }
          session = stripe_call(idempotency_key: fetch(input, :idempotency_key)) do |client, opts|
            client.v1.checkout.sessions.create(params, opts)
          end
          { "id" => session.id, "url" => session.url }
        end
      end

      # input: checkout_session_id. Returns {"status", "subscription_id"}.
      class RetrieveCheckoutSession < Base
        activity_name "StripeRetrieveCheckoutSession"

        def execute(input) = answer(retrieve(fetch(input, :checkout_session_id)))

        private

        def retrieve(id) = stripe_call { |client, opts| client.v1.checkout.sessions.retrieve(id, {}, opts) }

        def answer(session) = { "status" => session.status, "subscription_id" => session.subscription }
      end

      # Closes a Checkout session nobody should pay any more. Same input and
      # answer: when the customer paid it just before, status is "complete".
      class CloseCheckoutSession < RetrieveCheckoutSession
        activity_name "StripeCloseCheckoutSession"

        def execute(input)
          id = fetch(input, :checkout_session_id)
          session = retrieve(id)
          session = expire(id) if session.status == "open"
          answer(session)
        end

        private

        def expire(id)
          stripe_call { |client, opts| client.v1.checkout.sessions.expire(id, {}, opts) }
        rescue Temporalio::Error::ApplicationError => e
          raise unless e.type == "StripeInvalidRequest"

          retrieve(id) # paid or expired between the two calls
        end
      end

      # Puts a finished period's overage on an invoice, once. input:
      # period_id, stripe_customer_id, amount, currency, description, and
      # draft_invoice_id and subscription_live. Returns {"invoice_item_id"}.
      #
      # It goes on the draft renewal invoice while that is open, otherwise it
      # waits for the next invoice, and gets one of its own when the
      # subscription has ended. The item carries the period's id, so a retry
      # finds it even after Stripe has forgotten the idempotency key.
      class BillUsage < Base
        activity_name "StripeBillUsage"

        def execute(input)
          item = find(input) || create(input, optional(input, :draft_invoice_id))
          bill_now(input) if item["invoice"].nil? && !fetch(input, :subscription_live)
          { "invoice_item_id" => item.fetch("id") }
        end

        private

        def key(input) = "jwallet-usage-#{fetch(input, :period_id)}"

        def find(input)
          items = stripe_call do |client, opts|
            client.v1.invoice_items.list({ customer: fetch(input, :stripe_customer_id), limit: 100 }, opts)
          end
          items.data.map { self.class.plain(it) }.find { it.dig("metadata", "jwallet_period_id") == fetch(input, :period_id) }
        end

        def create(input, invoice)
          params = { customer: fetch(input, :stripe_customer_id), amount: Integer(fetch(input, :amount)),
                     currency: fetch(input, :currency).downcase, description: fetch(input, :description),
                     metadata: { jwallet_period_id: fetch(input, :period_id) }, invoice: }.compact
          suffix = invoice ? "" : "-pending"
          self.class.plain(
            stripe_call(idempotency_key: key(input) + suffix) { |client, opts| client.v1.invoice_items.create(params, opts) }
          )
        rescue Temporalio::Error::ApplicationError => e
          raise unless invoice && e.type == "StripeInvalidRequest"

          create(input, nil) # the draft was finalised in the meantime
        end

        def bill_now(input)
          params = { customer: fetch(input, :stripe_customer_id), auto_advance: true, pending_invoice_items_behavior: "include",
                     description: fetch(input, :description) }
          stripe_call(idempotency_key: "#{key(input)}-invoice") { |client, opts| client.v1.invoices.create(params, opts) }
        end
      end

      # input: invoice_id. Returns {"snapshot", "observed_at"}.
      class RetrieveInvoice < Base
        activity_name "StripeRetrieveInvoice"

        def execute(input)
          observed_at = Time.now.utc
          invoice = stripe_call do |client, opts|
            client.v1.invoices.retrieve(fetch(input, :invoice_id), { expand: ["payments"] }, opts)
          end
          { "snapshot" => Billing.invoice_snapshot(self.class.plain(invoice)), "observed_at" => observed_at.iso8601(6) }
        end
      end

      # A link to Stripe's page for cards and invoices. input: customer_id,
      # return_url. Returns {"url"}. Plans are changed in J-Wallet only, so the
      # page offers neither plan changes nor cancelling.
      class CreatePortalSession < Base
        activity_name "StripeCreatePortalSession"

        FEATURES = { payment_method_update: { enabled: true }, invoice_history: { enabled: true },
                     customer_update: { enabled: true, allowed_updates: %w[email address name tax_id] },
                     subscription_cancel: { enabled: false }, subscription_update: { enabled: false } }.freeze

        def execute(input)
          params = { customer: fetch(input, :customer_id), return_url: fetch(input, :return_url), configuration: }
          { "url" => stripe_call { |client, opts| client.v1.billing_portal.sessions.create(params, opts) }.url }
        end

        private

        def configuration
          params = { active: true, limit: 100 }
          existing = stripe_call { |client, opts| client.v1.billing_portal.configurations.list(params, opts) }
          (existing.data.find { self.class.plain(it).dig("metadata", "jwallet") == "1" } || configure).id
        end

        def configure
          params = { features: FEATURES, metadata: { jwallet: "1" } }
          stripe_call(idempotency_key: "jwallet-portal-configuration-1") do |client, opts|
            client.v1.billing_portal.configurations.create(params, opts)
          end
        end
      end
    end
  end
end
