# frozen_string_literal: true

require "digest"

# Resolves API keys to merchants through core, cached so a busy merchant
# costs one lookup a minute. Revoking or rolling a key from the dashboard
# drops it from the cache, which all processes share when REDIS_URL is set;
# a key revoked any other way may keep working for CACHE_TTL.
module MerchantApiKeys
  CACHE_TTL = 60.seconds

  module_function

  # The merchant id. Raises GRPC::Unauthenticated for a key that does not work.
  def merchant_id(secret)
    Rails.cache.fetch(cache_key(Digest::SHA256.hexdigest(secret)), expires_in: CACHE_TTL) do |_, options|
      key = CoreClient.merchants.authenticate_api_key(Jwallet::Core::V1::AuthenticateApiKeyRequest.new(secret:),
                                                      deadline: CoreClient.deadline)
      # A rolled key must not outlive its expiry in the cache.
      options.expires_in = (key.expires_at_unix - Time.now.to_i).clamp(1, CACHE_TTL.to_i) if key.expires_at_unix.positive?
      key.merchant_id
    end
  end

  # Known good within the last minute, so a refused neighbour cannot block it.
  def cached?(secret) = Rails.cache.exist?(cache_key(Digest::SHA256.hexdigest(secret)))

  def forget(secret_sha256) = Rails.cache.delete(cache_key(secret_sha256))

  def cache_key(secret_sha256) = "api_key:#{secret_sha256}"
  private_class_method :cache_key
end
