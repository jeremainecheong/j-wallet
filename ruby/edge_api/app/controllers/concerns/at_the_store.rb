# frozen_string_literal: true

# For the till's pages about the online store, which hands over at one location.
module AtTheStore
  private

  def store = CoreClient.store
  def shop = @shop ||= store.get_store(Jwallet::Core::V1::GetStoreRequest.new(merchant_id:), deadline:)

  # Only somebody who is kept to some locations needs the shop looked up.
  def store_here?
    kept_to = @team_session.location_ids
    kept_to.nil? || @team_session.may?("store.hand_over", place: shop.location_id, kept_to:)
  end

  def store_here! = store_here? || raise(not_permitted("The online store is not at your location."))
end
