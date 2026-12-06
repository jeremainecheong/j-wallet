# frozen_string_literal: true

# Signed, expiring buyer session tokens (HMAC via ActiveSupport's
# MessageVerifier). The token carries the buyer id and when it was issued,
# so BuyerSessions can refuse tokens issued before a sign-out everywhere.
class BuyerToken
  PURPOSE = :buyer_session
  TTL = 12 * 60 * 60

  # A verified token. Tokens from before issue times were recorded count
  # as issued at 0.
  Session = Data.define(:buyer_id, :issued_at_ms)

  def self.default
    @default ||= new(Rails.application.key_generator.generate_key("jwallet buyer session", 32))
  end

  def initialize(secret)
    @verifier = ActiveSupport::MessageVerifier.new(secret, digest: "SHA256", serializer: JSON)
  end

  def issue(buyer_id, now: Time.now)
    @verifier.generate({ "b" => buyer_id, "t" => (now.to_r * 1000).floor }, purpose: PURPOSE, expires_in: TTL)
  end

  # The buyer id, or nil for a missing, tampered or expired token.
  def verify(token) = session(token)&.buyer_id

  # The Session, or nil for a missing, tampered or expired token.
  def session(token)
    return if token.nil? || token.empty?

    case (payload = @verifier.verified(token, purpose: PURPOSE))
    when String then Session.new(payload, 0)
    when Hash then Session.new(payload["b"], payload["t"].to_i) if payload["b"].is_a?(String)
    end
  end
end
