# frozen_string_literal: true

require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Saved-card activities for the SaveCard and RemoveCard workflows.
      # Buyers' Customers live on the platform account.
      class CreateCustomer < Base
        activity_name "StripeCreateCustomer"

        # input: buyer_id, email, customer_idempotency_key (from core, derived
        # from the buyer, so a retry or a second save returns the same
        # Customer). Returns {"customer_id"}.
        def execute(input)
          params = { email: fetch(input, :email), metadata: { jwallet_buyer_id: fetch(input, :buyer_id) } }
          customer = stripe_call(idempotency_key: fetch(input, :customer_idempotency_key)) do |client, opts|
            client.v1.customers.create(params, opts)
          end
          { "customer_id" => customer.id }
        end
      end

      # Attaches a card to the buyer's Customer and returns the display
      # details J-Wallet stores. With a Stripe test token (pm_card_visa) Stripe
      # creates a new PaymentMethod, so the result's id is the one to keep.
      class AttachPaymentMethod < Base
        activity_name "StripeAttachPaymentMethod"

        # input: payment_method_id, customer_id, idempotency_key. Returns
        # {"payment_method_id", "brand", "last4", "exp_month", "exp_year"}.
        # A card Stripe refuses fails with StripeCardError (no retry).
        def execute(input)
          pm = stripe_call(idempotency_key: fetch(input, :idempotency_key)) do |client, opts|
            client.v1.payment_methods.attach(fetch(input, :payment_method_id), { customer: fetch(input, :customer_id) }, opts)
          end
          self.class.card(pm)
        end

        def self.card(payment_method)
          pm = Base.plain(payment_method)
          card = pm["card"] or raise Temporalio::Error::ApplicationError.new(
            "only cards can be saved", type: "StripeInvalidRequest", non_retryable: true
          )
          { "payment_method_id" => pm.fetch("id"), "brand" => card.fetch("brand"), "last4" => card.fetch("last4"),
            "exp_month" => card.fetch("exp_month"), "exp_year" => card.fetch("exp_year") }
        end
      end

      # Deletes the Customer of a deleted account, which also detaches their
      # cards and bank accounts. One that is already gone counts as done.
      class DeleteCustomer < Base
        activity_name "StripeDeleteCustomer"

        # input: customer_id. Returns {"deleted" => true}.
        def execute(input)
          stripe_call { |client, opts| client.v1.customers.delete(fetch(input, :customer_id), {}, opts) }
          { "deleted" => true }
        rescue Temporalio::Error::ApplicationError => e
          raise unless e.type == "StripeInvalidRequest" && e.message.include?("No such customer")

          { "deleted" => true }
        end
      end

      # Detaches a removed card. Detaching one that is already detached
      # counts as done.
      class DetachPaymentMethod < Base
        activity_name "StripeDetachPaymentMethod"

        # input: payment_method_id. Returns {"detached" => true}.
        def execute(input)
          stripe_call { |client, opts| client.v1.payment_methods.detach(fetch(input, :payment_method_id), {}, opts) }
          { "detached" => true }
        rescue Temporalio::Error::ApplicationError => e
          raise unless e.type == "StripeInvalidRequest" && e.message.include?("not attached")

          { "detached" => true }
        end
      end
    end
  end
end
