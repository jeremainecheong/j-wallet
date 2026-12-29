# frozen_string_literal: true

# Downloading a buyer's data and deleting their account, from core. Codes and
# refusals come back as [code, message] pairs for a mutation's errors.
module PersonalData
  V1 = Jwallet::Core::V1

  Standing = Data.define(:delete_at, :blockers)

  module_function

  # nil for sandbox guests, who have no account.
  def find(core, buyer_id:, deadline:)
    standing(core.personal_data.get_personal_data(V1::GetPersonalDataRequest.new(buyer_id:), deadline:))
  rescue GRPC::NotFound
    nil
  end

  def standing(now)
    Standing.new(delete_at: now.delete_at_unix.zero? ? nil : Time.at(now.delete_at_unix).utc, blockers: now.blockers.to_a)
  end

  def refusal(error)
    case error
    when GRPC::Unauthenticated
      [error.metadata["error-code"] == "code_expired" ? "CODE_EXPIRED" : "CODE_INVALID", error.details.upcase_first]
    when GRPC::ResourceExhausted then ["RATE_LIMITED", "Too many codes. Wait a few minutes and try again."]
    when GRPC::FailedPrecondition then ["NOT_DELETABLE", "Something about money has to be settled first."]
    when GRPC::NotFound then ["NOT_ALLOWED", "Sandbox buyers have no account."]
    else ["RETRY", "That did not go through. Try again."]
    end
  end
end
