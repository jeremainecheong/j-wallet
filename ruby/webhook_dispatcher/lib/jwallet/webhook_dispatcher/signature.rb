# frozen_string_literal: true

require "openssl"

module Jwallet
  module WebhookDispatcher
    # Signs webhook bodies the way Stripe does, so merchants can reuse what
    # they know:
    #
    #   JWallet-Signature: t=1733475600,v1=<hex HMAC-SHA256 of "t.body">
    #
    # The timestamp is part of the signed string, so a captured request cannot
    # be replayed outside the tolerance window. A header may carry several v1
    # values while a secret is being rotated; any one matching is enough.
    module Signature
      HEADER = "JWallet-Signature"
      DEFAULT_TOLERANCE = 300

      class VerificationError < StandardError; end

      module_function

      def header(body, secret, timestamp: Time.now.to_i)
        "t=#{timestamp},v1=#{compute(body, secret, timestamp)}"
      end

      def compute(body, secret, timestamp)
        OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.#{body}")
      end

      # What a merchant runs on receipt. Raises VerificationError unless the
      # header is well formed, fresh, and signed with the secret.
      def verify!(body, header, secret, tolerance: DEFAULT_TOLERANCE, now: Time.now.to_i)
        timestamp, signatures = parse(header)
        raise VerificationError, "timestamp outside tolerance" if (now - Integer(timestamp)).abs > tolerance

        expected = compute(body, secret, timestamp)
        raise VerificationError, "no signature matches" unless signatures.any? { |sig| OpenSSL.secure_compare(sig, expected) }

        true
      end

      # Returns the timestamp and the v1 signatures of a header.
      def parse(header)
        pairs = header.to_s.split(",").filter_map { |part| part.strip.split("=", 2) if part.include?("=") }
        timestamp = pairs.assoc("t")&.last
        signatures = pairs.filter_map { |key, value| value if key == "v1" }
        raise VerificationError, "malformed signature header" unless timestamp&.match?(/\A\d+\z/) && signatures.any?

        [timestamp, signatures]
      end
    end
  end
end
