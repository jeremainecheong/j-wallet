# frozen_string_literal: true

# Signed, expiring buyer session tokens (HMAC via ActiveSupport's
# MessageVerifier). The token carries the buyer id and when it was issued,
# so BuyerSessions can refuse tokens issued before a sign-out everywhere.
class BuyerToken
  PURPOSE = :buyer_session
  TTL = 12 * 60 * 60
  # One that locks itself when it is not used can be kept for longer: BuyerSessions asks for a passkey first.
  LOCKING_TTL = 30 * 24 * 60 * 60

  # A verified token. Tokens from before issue times were recorded count
  # as issued at 0.
  Session = Data.define(:buyer_id, :issued_at_ms, :locks) do
    def ttl = BuyerToken.ttl(locks:)
  end

  def self.ttl(locks:) = locks ? LOCKING_TTL : TTL

  def self.default
    @default ||= new(Rails.application.key_generator.generate_key("jwallet buyer session", 32))
  end

  def initialize(secret)
    @verifier = ActiveSupport::MessageVerifier.new(secret, digest: "SHA256", serializer: JSON)
  end

  def issue(buyer_id, locks: false, now: Time.now)
    payload = { "b" => buyer_id, "t" => (now.to_r * 1000).floor }
    payload["k"] = true if locks
    @verifier.generate(payload, purpose: PURPOSE, expires_in: self.class.ttl(locks:))
  end

  # The buyer id, or nil for a missing, tampered or expired token.
  def verify(token) = session(token)&.buyer_id

  # The Session, or nil for a missing, tampered or expired token.
  def session(token)
    return if token.nil? || token.empty?

    case (payload = @verifier.verified(token, purpose: PURPOSE))
    when String then Session.new(payload, 0, false)
    when Hash then Session.new(payload["b"], payload["t"].to_i, payload["k"] == true) if payload["b"].is_a?(String)
    end
  end
end
