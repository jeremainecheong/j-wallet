# frozen_string_literal: true

require "digest"

# Resolves dashboard session tokens through core. Reads may use an answer up
# to CACHE_TTL old, so a page's calls cost one lookup; anything that changes
# data asks core again, so a removed member or lowered role stops at once.
module TeamSessions
  PREFIX = "ses_"
  CACHE_TTL = 10.seconds

  # permissions is empty, and the merchant fields nil, when no merchant was named.
  Session = Data.define(:id, :user_id, :merchant_id, :organisation_id, :mode, :permissions) do
    def allows?(permission) = permissions.include?(permission)
  end

  module_function

  def token?(secret) = secret.to_s.start_with?(PREFIX)

  # Raises GRPC::Unauthenticated for an ended session and GRPC::NotFound for
  # a merchant the user has no access to.
  def resolve(token, merchant_id: nil, fresh: false)
    key = "team_session:#{Digest::SHA256.hexdigest("#{token}:#{merchant_id}")}"
    Session.new(**Rails.cache.fetch(key, expires_in: CACHE_TTL, force: fresh) { lookup(token, merchant_id) })
  end

  def lookup(token, merchant_id)
    request = Jwallet::Core::V1::AuthenticateSessionRequest.new(token:, merchant_id: merchant_id.to_s)
    response = CoreClient.accounts.authenticate_session(request, deadline: CoreClient.deadline)
    access = response.access
    { id: response.session_id, user_id: response.user.id, merchant_id: access&.merchant_id,
      organisation_id: access&.organisation_id, mode: access&.mode, permissions: access&.permissions.to_a }
  end
  private_class_method :lookup
end
