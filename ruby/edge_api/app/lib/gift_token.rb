# frozen_string_literal: true

# Lets whoever bought a gift card see it once it is paid for, without an
# account: the order that sells it, signed. The order's id alone is not enough,
# because the shop's staff know that too.
class GiftToken
  PURPOSE = :gift_card
  TTL = 90 * 24 * 60 * 60

  def self.default
    @default ||= new(Rails.application.key_generator.generate_key("jwallet gift card", 32))
  end

  def initialize(secret)
    @verifier = ActiveSupport::MessageVerifier.new(secret, digest: "SHA256", serializer: JSON)
  end

  def issue(order_id) = @verifier.generate(order_id, purpose: PURPOSE, expires_in: TTL)
  def for?(token, order_id) = @verifier.verified(token.to_s, purpose: PURPOSE) == order_id
end
