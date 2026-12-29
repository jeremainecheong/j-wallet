# frozen_string_literal: true

require_relative "saved_cards"
require_relative "recovery/sweeper"

module Jwallet
  module Orchestrator
    # Buyers' bank accounts: linking and unlinking them, and the pass that
    # starts automatic top-ups. Core decides; these make the Stripe calls in
    # between. A bank top-up itself runs in PaymentWorkflow.
    module Banks
      V1 = Jwallet::Core::V1

      class << self
        attr_writer :stub

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::BankTopupsService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end
      end

      # Input: {buyer_id, payment_method_id, bank_name, last4, account_type,
      # fingerprint}. Returns the linked account.
      class CoreRecordBankAccount < Temporalio::Activity::Definition
        def execute(input)
          fields = input.slice("buyer_id", "bank_name", "last4", "account_type", "fingerprint").transform_keys(&:to_sym)
          request = V1::RecordBankAccountRequest.new(stripe_payment_method_id: input.fetch("payment_method_id"), **fields)
          account = Banks.stub.record_bank_account(request).bank_account
          { "id" => account.id, "bank_name" => account.bank_name, "last4" => account.last4,
            "account_type" => account.account_type, "stripe_payment_method_id" => account.stripe_payment_method_id }
        rescue *SavedCards::NON_RETRYABLE => e
          raise Temporalio::Error::ApplicationError.new(e.details, type: "Core#{e.class.name.split('::').last}",
                                                                   non_retryable: true)
        end
      end

      # Has core start the automatic top-ups that are due, then starts their
      # payment workflows. If that second half is lost, the recovery sweep
      # finds the attempts core committed.
      class RunBankTopupSweep < Recovery::Sweeper
        activity_name "RunBankTopupSweep"

        def execute(_input = nil)
          answer = Banks.stub.run_bank_topup_sweep(V1::RunBankTopupSweepRequest.new)
          answer.attempts.each { |attempt| start("PaymentWorkflow", input(attempt), id: "card-payment-#{attempt.attempt_id}") }
          { "started" => answer.attempts.size, "collected" => answer.collected }
        end

        private

        def input(attempt)
          { "attempt_id" => attempt.attempt_id, "kind" => attempt.kind, "amount_minor" => attempt.amount.amount_minor,
            "currency" => attempt.amount.currency, "capture_method" => attempt.capture_method,
            "stripe_payment_method_id" => attempt.stripe_payment_method_id, "stripe_customer_id" => attempt.stripe_customer_id,
            "payment_type" => attempt.payment_type, "recurring" => attempt.recurring.to_s, "created_at" => attempt.created_at }
        end
      end

      ACTIVITIES = [CoreRecordBankAccount, RunBankTopupSweep].freeze

      # Links one bank account: the buyer's Stripe Customer, the buyer's
      # agreement in Stripe, then core's record. When core refuses the
      # account, Stripe forgets it again.
      #
      # Id: link-bank-<buyer_id>-<client key>, started like SaveCard.
      class LinkBank < SavedCards::SaveCard
        # Input: {"buyer_id", "payment_method_id", "ip_address", "user_agent"}.
        def execute(input)
          buyer_id = input.fetch("buyer_id")
          customer_id = ensure_customer(buyer_id)
          account = Temporalio::Workflow.execute_activity(
            "StripeLinkBankAccount",
            input.slice("payment_method_id", "ip_address", "user_agent")
                 .merge("customer_id" => customer_id, "idempotency_key" => "jwallet-#{Temporalio::Workflow.info.workflow_id}"),
            **SavedCards::STRIPE
          )
          record(buyer_id, account)
        end

        private

        def record(buyer_id, account)
          linked = core("CoreRecordBankAccount", account.merge("buyer_id" => buyer_id))
          # Already linked under an earlier id: this one is a duplicate.
          forget(account) unless linked["stripe_payment_method_id"] == account["payment_method_id"]
          linked
        rescue Temporalio::Error::ActivityError
          forget(account)
          raise
        end

        def forget(account)
          Temporalio::Workflow.execute_activity("StripeDetachPaymentMethod", account.slice("payment_method_id"),
                                                **SavedCards::DETACH)
        end
      end

      # Run by the bank-topups schedule.
      class Sweep < Temporalio::Workflow::Definition
        workflow_name "BankTopupSweep"

        def execute(_input = nil)
          retry_policy = Temporalio::RetryPolicy.new(max_attempts: 3)
          Temporalio::Workflow.execute_activity("RunBankTopupSweep", {}, start_to_close_timeout: 120, retry_policy:)
        end
      end

      WORKFLOWS = [LinkBank, Sweep].freeze
    end
  end
end
