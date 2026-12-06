# frozen_string_literal: true

# Signed, expiring buyer session tokens (HMAC via ActiveSupport's
# MessageVerifier). The token carries only the buyer id.
class BuyerToken
  PURPOSE = :buyer_session
  TTL = 12 * 60 * 60

  def self.default
    @default ||= new(Rails.application.key_generator.generate_key("jwallet buyer session", 32))
  end

  def initialize(secret)
    @verifier = ActiveSupport::MessageVerifier.new(secret, digest: "SHA256", serializer: JSON)
  end

  def issue(buyer_id)
    @verifier.generate(buyer_id, purpose: PURPOSE, expires_in: TTL)
  end

  # The buyer id, or nil for a missing, tampered or expired token.
  def verify(token)
    return if token.nil? || token.empty?

    @verifier.verified(token, purpose: PURPOSE)
  end
end
