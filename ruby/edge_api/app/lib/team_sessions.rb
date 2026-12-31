# frozen_string_literal: true

require "digest"

# Resolves dashboard session tokens through core. Reads may use an answer up
# to CACHE_TTL old, so a page's calls cost one lookup; anything that changes
# data asks core again, so a removed member or lowered role stops at once.
module TeamSessions
  PREFIX = "ses_"
  CACHE_TTL = 10.seconds

  # role and the merchant fields are nil when no merchant was named; then nothing is allowed.
  # location_ids: where they may be (none in it: nowhere), nil for everywhere.
  Session = Data.define(:id, :user_id, :merchant_id, :organisation_id, :mode, :role, :active, :location_ids) do
    # action: one of those in ruby/gems/jwallet-policy/rules/actions.cedarschema.
    def may?(action, **) = Jwallet::Policy.member(role, shop_active: active).may?(action, **)
    # For core to keep an answer or a change to those locations.
    def within = location_ids && Jwallet::Core::V1::LocationLimit.new(location_ids:)
  end

  module_function

  def token?(secret) = secret.to_s.start_with?(PREFIX)

  # Raises GRPC::Unauthenticated for an ended session and GRPC::NotFound for
  # a merchant the user has no access to.
  def resolve(token, merchant_id: nil, fresh: false)
    key = "team_session:v3:#{Digest::SHA256.hexdigest("#{token}:#{merchant_id}")}"
    Session.new(**Rails.cache.fetch(key, expires_in: CACHE_TTL, force: fresh) { lookup(token, merchant_id) })
  end

  def lookup(token, merchant_id)
    request = Jwallet::Core::V1::AuthenticateSessionRequest.new(token:, merchant_id: merchant_id.to_s)
    response = CoreClient.accounts.authenticate_session(request, deadline: CoreClient.deadline)
    access = response.access
    limit = access&.within
    { id: response.session_id, user_id: response.user.id, merchant_id: access&.merchant_id,
      organisation_id: access&.organisation_id, mode: access&.mode, role: access&.role, active: active?(access),
      location_ids: limit&.location_ids&.to_a }
  end

  # A core from before 2027 does not say the status. It leaves out the
  # permissions to change things at a merchant that is not active.
  def active?(access)
    return false if access.nil?
    return access.status == "ACTIVE" if access.status.present?

    access.permissions.any? { it != "business.view" }
  end
  private_class_method :lookup, :active?
end
