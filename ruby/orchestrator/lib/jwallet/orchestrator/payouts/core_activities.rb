# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/error"
require_relative "core_stub"

module Jwallet
  module Orchestrator
    module Payouts
      # Activities that report payout steps to core over gRPC (task queue
      # jwallet-core). Inputs and results are Hashes with string keys.
      #
      # Errors: a refusal from core (invalid input, not found, a step that
      # does not fit the payout's state) is non-retryable, type CoreRejected;
      # anything else, such as core being down, is retried by Temporal.
      module CoreActivities
        V1 = Jwallet::Core::V1
        REJECTIONS = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze

        # Shared by the activities below.
        class Base < Temporalio::Activity::Definition
          private

          def core = CoreStub.payouts

          def call
            yield
          rescue *REJECTIONS => e
            raise Temporalio::Error::ApplicationError.new(e.details, type: "CoreRejected", non_retryable: true)
          end

          def payout_hash(payout)
            {
              "payout_id" => payout.id, "merchant_id" => payout.merchant_id, "stripe_account_id" => payout.stripe_account_id,
              "amount_minor" => payout.amount.amount_minor, "currency" => payout.amount.currency,
              "status" => payout.status.to_s.delete_prefix("PAYOUT_STATUS_"), "stripe_transfer_id" => payout.stripe_transfer_id,
              "stripe_payout_id" => payout.stripe_payout_id, "stripe_reversal_id" => payout.stripe_reversal_id,
              "failure_code" => payout.failure_code, "method" => payout["method"].to_s.delete_prefix("PAYOUT_METHOD_"),
              "bank_account_id" => payout.bank_account_id
            }
          end
        end

        # {currency, minimum_minor, date (opt)} -> [merchant_id, ...]
        class ListDue < Base
          activity_name "CoreListDuePayouts"

          def execute(input)
            call do
              request = V1::ListDuePayoutsRequest.new(currency: input.fetch("currency"),
                                                      minimum_minor: input.fetch("minimum_minor"), date: input["date"].to_s,
                                                      after_merchant_id: input["after"].to_s, limit: input["limit"].to_i)
              core.list_due_payouts(request).merchant_ids.to_a
            end
          end
        end

        # {key, merchant_id, currency, minimum_minor} -> payout, or {"skipped_reason"}
        class Create < Base
          activity_name "CoreCreatePayout"

          def execute(input)
            call do
              request = V1::CreatePayoutRequest.new(
                idempotency: V1::IdempotencyContext.new(actor: "orchestrator", key: input.fetch("key")),
                merchant_id: input.fetch("merchant_id"), currency: input.fetch("currency"),
                minimum_minor: input.fetch("minimum_minor")
              )
              response = core.create_payout(request)
              response.payout ? payout_hash(response.payout) : { "skipped_reason" => response.skipped_reason }
            end
          end
        end

        # {payout_id} -> payout
        class Get < Base
          activity_name "CoreGetPayout"

          def execute(input)
            call { payout_hash(core.get_payout(V1::GetPayoutRequest.new(id: input.fetch("payout_id"))).payout) }
          end
        end

        # {payout_id, stripe_transfer_id} -> payout
        class RecordTransfer < Base
          activity_name "CoreRecordPayoutTransfer"

          def execute(input)
            call do
              request = V1::RecordPayoutTransferRequest.new(payout_id: input.fetch("payout_id"),
                                                            stripe_transfer_id: input.fetch("stripe_transfer_id"))
              payout_hash(core.record_payout_transfer(request).payout)
            end
          end
        end

        # {payout_id, stripe_payout_id, arrival_date (opt, unix seconds)} -> payout
        class RecordSent < Base
          activity_name "CoreRecordPayoutSent"

          def execute(input)
            call do
              request = V1::RecordPayoutSentRequest.new(payout_id: input.fetch("payout_id"),
                                                        stripe_payout_id: input.fetch("stripe_payout_id"),
                                                        arrival_date: input["arrival_date"].to_i)
              payout_hash(core.record_payout_sent(request).payout)
            end
          end
        end

        # {payout_id, stripe_payout_id} -> payout
        class MarkPaid < Base
          activity_name "CoreMarkPayoutPaid"

          def execute(input)
            call do
              request = V1::MarkPayoutPaidRequest.new(payout_id: input.fetch("payout_id"),
                                                      stripe_payout_id: input.fetch("stripe_payout_id"))
              payout_hash(core.mark_payout_paid(request).payout)
            end
          end
        end

        # {payout_id, failure_code} -> payout
        class MarkFailed < Base
          activity_name "CoreMarkPayoutFailed"

          def execute(input)
            call do
              request = V1::MarkPayoutFailedRequest.new(payout_id: input.fetch("payout_id"),
                                                        failure_code: input.fetch("failure_code"))
              payout_hash(core.mark_payout_failed(request).payout)
            end
          end
        end

        # {payout_id, failure_code, stripe_payout_id (opt)} -> payout, now standard
        class Downgrade < Base
          activity_name "CoreDowngradePayout"

          def execute(input)
            call do
              request = V1::DowngradePayoutRequest.new(payout_id: input.fetch("payout_id"),
                                                       failure_code: input.fetch("failure_code"),
                                                       stripe_payout_id: input["stripe_payout_id"].to_s)
              payout_hash(core.downgrade_payout(request).payout)
            end
          end
        end

        # {payout_id, stripe_reversal_id (opt)} -> payout
        class Release < Base
          activity_name "CoreReleasePayout"

          def execute(input)
            call do
              request = V1::ReleasePayoutRequest.new(payout_id: input.fetch("payout_id"),
                                                     stripe_reversal_id: input["stripe_reversal_id"].to_s)
              payout_hash(core.release_payout(request).payout)
            end
          end
        end

        ALL = [ListDue, Create, Get, RecordTransfer, RecordSent, MarkPaid, MarkFailed, Downgrade, Release].freeze
      end
    end
  end
end
