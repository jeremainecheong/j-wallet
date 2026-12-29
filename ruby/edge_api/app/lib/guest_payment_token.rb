# frozen_string_literal: true

# Lets someone without an account follow the one card payment they started,
# and nothing else: a signed attempt id. Buyers follow theirs by signing in.
class GuestPaymentToken
  PURPOSE = :guest_payment
  TTL = 24 * 60 * 60

  def self.default
    @default ||= new(Rails.application.key_generator.generate_key("jwallet guest payment", 32))
  end

  def initialize(secret)
    @verifier = ActiveSupport::MessageVerifier.new(secret, digest: "SHA256", serializer: JSON)
  end

  def issue(attempt_id) = @verifier.generate(attempt_id, purpose: PURPOSE, expires_in: TTL)

  # nil for a missing, tampered or expired token.
  def attempt_id(token)
    id = @verifier.verified(token.to_s, purpose: PURPOSE)
    id if id.is_a?(String)
  end
end
