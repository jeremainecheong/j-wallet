# frozen_string_literal: true

# A buyer's email choices, from core.
module EmailPreferences
  V1 = Jwallet::Core::V1

  module_function

  # Sandbox guests have no address, so nothing to choose.
  def list(core, buyer_id:, deadline:)
    core.buyers.get_buyer_account(V1::GetBuyerAccountRequest.new(buyer_id:), deadline:)
    core.emails.list_email_preferences(V1::ListEmailPreferencesRequest.new(owner: "buyer:#{buyer_id}"), deadline:).preferences
  rescue GRPC::NotFound
    []
  end

  def set(core, buyer_id:, category:, enabled:, deadline:)
    request = V1::SetEmailPreferenceRequest.new(owner: "buyer:#{buyer_id}", category:, enabled:)
    core.emails.set_email_preference(request, deadline:).preferences
  end
end
