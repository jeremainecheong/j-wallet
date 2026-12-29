# frozen_string_literal: true

require "time"
require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Connect activities for the MerchantOnboarding workflow.
      #
      # Accounts follow ADR 0006: Express dashboard, Stripe collects the
      # requirements, the platform pays fees and bears losses, and payouts are
      # manual so J-Wallet decides when money leaves.
      class CreateConnectedAccount < Base
        activity_name "StripeCreateConnectedAccount"

        # input (core's GetConnectedAccountRequest plus workflow_id):
        # merchant_id, idempotency_key, business_name, business_type, country,
        # email, requested_capabilities, workflow_id. Returns {"account_id"}.
        # The key is committed in core before this runs, so a retry after a
        # lost response returns the same account instead of creating another.
        def execute(input)
          account = stripe_call(idempotency_key: fetch(input, :idempotency_key)) do |client, opts|
            client.v1.accounts.create(self.class.params(input), opts)
          end
          { "account_id" => account.id }
        end

        def self.params(input)
          input = Base.plain(input)
          {
            country: input.fetch("country"),
            email: input.fetch("email"),
            business_type: input.fetch("business_type"),
            business_profile: { name: input.fetch("business_name") },
            controller: {
              stripe_dashboard: { type: "express" },
              fees: { payer: "application" },
              losses: { payments: "application" },
              requirement_collection: "stripe"
            },
            capabilities: input.fetch("requested_capabilities").to_h { |name| [name.to_sym, { requested: true }] },
            settings: { payouts: { schedule: { interval: "manual" } } },
            metadata: { jwallet_merchant_id: input.fetch("merchant_id"), jwallet_workflow_id: input.fetch("workflow_id") }
          }
        end
      end

      # A single-use link to Stripe's hosted onboarding form. Links expire
      # within minutes and change nothing, so no idempotency key is needed.
      class CreateAccountLink < Base
        activity_name "StripeCreateAccountLink"

        # input: account_id, return_url, refresh_url. Returns {"url", "expires_at"}.
        def execute(input)
          params = { account: fetch(input, :account_id), type: "account_onboarding",
                     collection_options: { fields: "eventually_due" },
                     return_url: fetch(input, :return_url), refresh_url: fetch(input, :refresh_url) }
          link = stripe_call { |client, opts| client.v1.account_links.create(params, opts) }
          { "url" => link.url, "expires_at" => link.expires_at }
        end
      end

      # Reads a connected account and keeps only what core needs to judge it:
      # capability statuses, requirement names and which bank account it is paid
      # on (as Stripe shows it to the owner: the bank and the last digits).
      class RetrieveAccount < Base
        activity_name "StripeRetrieveAccount"

        REQUIREMENT_LISTS = %w[currently_due eventually_due past_due pending_verification].freeze

        # input: account_id. Returns {"snapshot", "observed_at"}, the input of
        # core's ApplyAccountSnapshot. observed_at is taken before the read.
        def execute(input)
          observed_at = Time.now.utc.iso8601(6)
          account = stripe_call { |client, opts| client.v1.accounts.retrieve(fetch(input, :account_id), {}, opts) }
          { "snapshot" => self.class.snapshot(account), "observed_at" => observed_at }
        end

        def self.snapshot(account)
          account = Base.plain(account)
          requirements = account["requirements"] || {}
          {
            "id" => account.fetch("id"),
            "charges_enabled" => account["charges_enabled"] == true,
            "payouts_enabled" => account["payouts_enabled"] == true,
            "details_submitted" => account["details_submitted"] == true,
            "capabilities" => account["capabilities"] || {},
            "requirements" => REQUIREMENT_LISTS.to_h { |k| [k, Array(requirements[k])] }
                                               .merge("disabled_reason" => requirements["disabled_reason"],
                                                      "current_deadline" => requirements["current_deadline"]),
            "payout_account" => payout_account(account)
          }
        end

        # The account Stripe pays out to: the default for the account's currency.
        def self.payout_account(account)
          found = Array(account.dig("external_accounts", "data"))
          found = found.find { it["default_for_currency"] && it["currency"] == account["default_currency"] } || found.first
          return nil unless found

          { "id" => found["id"], "kind" => found["object"], "name" => found["bank_name"] || found["brand"],
            "last4" => found["last4"], "fingerprint" => found["fingerprint"],
            "instant" => Array(found["available_payout_methods"]).include?("instant") }
        end
      end
    end
  end
end
