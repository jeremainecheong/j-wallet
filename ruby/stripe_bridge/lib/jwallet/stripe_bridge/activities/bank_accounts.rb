# frozen_string_literal: true

require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Links a US bank account to the buyer's Customer for the LinkBank
      # workflow: a SetupIntent confirmed with the buyer's agreement (the
      # mandate), which is what allows later debits, also automatic ones.
      class LinkBankAccount < Base
        activity_name "StripeLinkBankAccount"

        # input: payment_method_id, customer_id, idempotency_key, ip_address,
        # user_agent (both part of the mandate). Returns {"payment_method_id",
        # "bank_name", "last4", "account_type", "fingerprint"}. An account the
        # bank would not confirm fails with StripeCardError (no retry).
        def execute(input)
          setup = stripe_call(idempotency_key: fetch(input, :idempotency_key)) do |client, opts|
            client.v1.setup_intents.create(params(input), opts)
          end
          setup = Base.plain(setup)
          unconfirmed!(setup) unless setup["status"] == "succeeded"

          self.class.account(setup.fetch("payment_method"))
        end

        def self.account(payment_method)
          bank = payment_method["us_bank_account"] or raise Temporalio::Error::ApplicationError.new(
            "not a US bank account", type: "StripeInvalidRequest", non_retryable: true
          )
          { "payment_method_id" => payment_method.fetch("id"), "bank_name" => bank["bank_name"] || "Bank account",
            "last4" => bank.fetch("last4"), "account_type" => bank["account_type"] || "checking",
            "fingerprint" => bank.fetch("fingerprint") }
        end

        UNCONFIRMED = "We could not confirm this account with your bank. Try another one."
        private_constant :UNCONFIRMED

        private

        def params(input)
          {
            customer: fetch(input, :customer_id), payment_method: fetch(input, :payment_method_id),
            payment_method_types: ["us_bank_account"], usage: "off_session", confirm: true, expand: ["payment_method"],
            mandate_data: { customer_acceptance: { type: "online", online: { ip_address: fetch(input, :ip_address),
                                                                             user_agent: fetch(input, :user_agent) } } }
          }
        end

        # Stripe would have to send test deposits to this account first. We
        # only take accounts that can be confirmed at once.
        def unconfirmed!(setup)
          message = setup.dig("last_setup_error", "message") || UNCONFIRMED
          raise Temporalio::Error::ApplicationError.new(message, type: "StripeCardError", non_retryable: true)
        end
      end
    end
  end
end
