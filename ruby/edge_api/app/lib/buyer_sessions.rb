# frozen_string_literal: true

require "digest"

# Refuses buyer tokens that were signed out, or issued before the account's
# last sign-out everywhere. Core holds that time; it is cached briefly so a
# request costs no extra core call, and a sign-out on this process clears the cache at
# once (other processes catch up within TTL).
module BuyerSessions
  TTL = 15.seconds

  module_function

  # The buyer id when the session is still good, else nil. token is the text
  # session was read from.
  def buyer_id(core, session, token)
    return if session.nil? || Rails.cache.exist?(ended_key(token))

    session.buyer_id if session.issued_at_ms >= valid_after_ms(core, session.buyer_id)
  rescue GRPC::Unavailable, GRPC::DeadlineExceeded => e
    # Every buyer operation needs core anyway; don't sign buyers out
    # because of a blip.
    Rails.logger.warn("buyer session check skipped: #{e.class}")
    session.buyer_id
  end

  # Ends one session, for as long as its token could still be used.
  def end(token) = Rails.cache.write(ended_key(token), 1, expires_in: BuyerToken::TTL)

  def forget(buyer_id) = Rails.cache.delete(key(buyer_id))

  def valid_after_ms(core, buyer_id)
    Rails.cache.fetch(key(buyer_id), expires_in: TTL) do
      request = Jwallet::Core::V1::GetBuyerAccountRequest.new(buyer_id:)
      core.buyers.get_buyer_account(request, deadline: CoreClient.deadline).account.sessions_valid_after_unix_ms
    rescue GRPC::NotFound, GRPC::InvalidArgument
      0 # sandbox demo buyers have no account
    end
  end

  def ended_key(token) = "buyer-sessions/ended/#{Digest::SHA256.hexdigest(token)}"
  def key(buyer_id) = "buyer-sessions/#{buyer_id}"
end
