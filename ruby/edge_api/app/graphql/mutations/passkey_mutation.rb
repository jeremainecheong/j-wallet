# frozen_string_literal: true

module Mutations
  # What passkey mutations share: how often one address may try, and what to say when core refuses.
  class PasskeyMutation < BaseMutation
    V1 = Jwallet::Core::V1
    TROUBLE = [GRPC::Unauthenticated, GRPC::NotFound, GRPC::FailedPrecondition, GRPC::Unavailable, GRPC::DeadlineExceeded].freeze

    private

    def limited? = !within_limit?(:passkey)
    def too_often = refuse(:RATE_LIMITED, "Too many tries. Wait a few minutes and try again.")
    def refuse(code, message) = { errors: [user_error(code.to_s, message)] }

    def refused(error)
      case error
      when GRPC::Unauthenticated
        return refuse(:PASSKEY_EXPIRED, "That took too long. Try again.") if error.metadata["error-code"] == "passkey_expired"

        refuse(:PASSKEY_REFUSED, "That passkey does not open this wallet. Use an emailed code instead.")
      when GRPC::NotFound then refuse(:NOT_ALLOWED, "Sign in with your email first. Guests have no account to add a passkey to.")
      when GRPC::FailedPrecondition then refuse(:TOO_MANY, "You have ten passkeys, the most there can be. Remove one first.")
      else refuse(:RETRY, "We could not check the passkey. Try again.")
      end
    end
  end
end
