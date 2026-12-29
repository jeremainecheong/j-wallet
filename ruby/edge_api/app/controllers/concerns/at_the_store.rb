# frozen_string_literal: true

# For the till's pages about the online store, which hands over at one location.
module AtTheStore
  private

  def store = CoreClient.store
  def shop = @shop ||= store.get_store(Jwallet::Core::V1::GetStoreRequest.new(merchant_id:), deadline:)

  def store_here!
    return if @team_session.location_ids.nil? || @team_session.may_be_at?(shop.location_id)

    raise api_error(403, "permission_error", "permission_denied", "The online store is not at your location.")
  end
end
