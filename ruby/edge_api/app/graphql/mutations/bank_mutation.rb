# frozen_string_literal: true

module Mutations
  # What the bank mutations share: the wallet they concern and how core's
  # refusals read.
  class BankMutation < BaseMutation
    private

    def wallet_id = Checkout.wallet_id(core, buyer_id: buyer_id!, currency: "USD", deadline: core_deadline)

    # Runs the block; empty is the payload's fields without their values.
    def guarded(**empty)
      yield
    rescue GRPC::NotFound
      { **empty, errors: [user_error("NOT_FOUND", "That bank account or card is not on your wallet.")] }
    rescue GRPC::InvalidArgument => e
      { **empty, errors: [user_error("INVALID", e.details)] }
    rescue GRPC::FailedPrecondition => e
      kyc = Kyc.refusal(e) or raise
      { **empty, errors: [user_error(*kyc)] }
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, Temporalio::Error
      { **empty, errors: [user_error("RETRY", "That did not go through. Try again; nothing happens twice.")] }
    end
  end
end
