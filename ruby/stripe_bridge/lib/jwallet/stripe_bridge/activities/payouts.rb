# frozen_string_literal: true

require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Stripe Connect money-out activities for the PayoutWorkflow. J-Wallet
      # decides when a merchant is paid (connected accounts use manual
      # payouts, ADR 0006), so these only carry out its instructions.
      #
      # Each create first looks for the object J-Wallet already made for this
      # payout (by transfer_group or metadata.jwallet_payout_id) and returns
      # it, then creates with an idempotency key derived from the payout id.
      # Together they mean a retry, even after Stripe's idempotency keys
      # expire, never sends a second transfer, payout or reversal.
      #
      # Objects carry metadata.jwallet_workflow_id so their webhooks are
      # routed to the workflow as stripe_event signals.
      module PayoutSupport
        private

        def metadata(input)
          { jwallet_payout_id: fetch(input, :payout_id), jwallet_workflow_id: fetch(input, :workflow_id) }
        end

        def ours(objects, payout_id)
          objects.find { |object| object.metadata && object.metadata["jwallet_payout_id"] == payout_id }
        end

        # A found object must be the one we asked for; anything else needs a
        # person, so it is not retried.
        def check!(object, input)
          return object if object.amount == Integer(fetch(input,
                                                          :amount_minor)) && object.currency == fetch(input, :currency).downcase

          raise Temporalio::Error::ApplicationError.new(
            "Stripe #{object.object} #{object.id} for payout #{fetch(input, :payout_id)} does not match its amount or currency",
            type: "StripeReferenceMismatch", non_retryable: true
          )
        end
      end

      # input: payout_id, workflow_id, amount_minor, currency, stripe_account_id,
      # ask (optional: 2 and up when an earlier ask was refused for lack of
      # funds). Returns the Transfer to the connected account.
      class CreateTransfer < Base
        include PayoutSupport

        activity_name "StripeCreateTransfer"

        def execute(input)
          payout_id = fetch(input, :payout_id)
          existing = stripe_call do |client, opts|
            ours(client.v1.transfers.list({ transfer_group: payout_id, limit: 10 }, opts).data, payout_id)
          end
          return Base.plain(check!(existing, input)) if existing

          params = { amount: Integer(fetch(input, :amount_minor)), currency: fetch(input, :currency).downcase,
                     destination: fetch(input, :stripe_account_id), transfer_group: payout_id, metadata: metadata(input) }
          key = ["payout:#{payout_id}:transfer", optional(input, :ask)].compact.join(":")
          stripe_call(idempotency_key: key) do |client, opts|
            Base.plain(client.v1.transfers.create(params, opts))
          end
        end
      end

      # input: payout_id, workflow_id, amount_minor, currency, stripe_account_id
      # Returns the Payout created on the connected account.
      class CreatePayout < Base
        include PayoutSupport

        activity_name "StripeCreatePayout"

        def execute(input)
          payout_id = fetch(input, :payout_id)
          account = fetch(input, :stripe_account_id)
          existing = stripe_call(stripe_account: account) do |client, opts|
            ours(client.v1.payouts.list({ limit: 100 }, opts).data, payout_id)
          end
          return Base.plain(check!(existing, input)) if existing

          params = { amount: Integer(fetch(input, :amount_minor)), currency: fetch(input, :currency).downcase,
                     metadata: metadata(input), statement_descriptor: "J-WALLET PAYOUT" }
          stripe_call(idempotency_key: "payout:#{payout_id}:payout", stripe_account: account) do |client, opts|
            Base.plain(client.v1.payouts.create(params, opts))
          end
        end
      end

      # input: stripe_payout_id, stripe_account_id. Returns the Payout.
      class RetrievePayout < Base
        activity_name "StripeRetrievePayout"

        def execute(input)
          id = fetch(input, :stripe_payout_id)
          stripe_call(stripe_account: fetch(input, :stripe_account_id)) do |client, opts|
            Base.plain(client.v1.payouts.retrieve(id, {}, opts))
          end
        end
      end

      # input: payout_id, workflow_id, stripe_transfer_id, amount_minor,
      # currency. Brings a failed payout's money back from the connected
      # account to the platform. Returns the TransferReversal.
      class CreateTransferReversal < Base
        include PayoutSupport

        activity_name "StripeCreateTransferReversal"

        def execute(input)
          payout_id = fetch(input, :payout_id)
          transfer_id = fetch(input, :stripe_transfer_id)
          existing = stripe_call do |client, opts|
            ours(client.v1.transfers.reversals.list(transfer_id, { limit: 100 }, opts).data, payout_id)
          end
          return Base.plain(check!(existing, input)) if existing

          params = { amount: Integer(fetch(input, :amount_minor)), metadata: metadata(input) }
          stripe_call(idempotency_key: "payout:#{payout_id}:reversal") do |client, opts|
            Base.plain(client.v1.transfers.reversals.create(transfer_id, params, opts))
          end
        end
      end
    end
  end
end
