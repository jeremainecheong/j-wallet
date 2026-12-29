# frozen_string_literal: true

require "json"
require "openssl"

module JWallet
  # Checking the webhooks J-Wallet sends you. Needs no API key.
  module Webhook
    HEADER = "JWallet-Signature"
    DEFAULT_TOLERANCE = 300

    module_function

    # Checks that a webhook came from J-Wallet and returns its event.
    #
    # body must be the raw request body, exactly as it arrived: parsing and
    # re-encoding the JSON breaks the signature. header is the
    # JWallet-Signature header. Pass several secrets while you move from one
    # endpoint to another.
    def construct_event(body, header, secret, tolerance: DEFAULT_TOLERANCE, now: Time.now.to_i)
      secrets = Array(secret)
      raise SignatureVerificationError, "no webhook secret given" if secrets.empty? || secrets.any? { |s| s.to_s.empty? }

      timestamp, signatures = parse(header)
      raise SignatureVerificationError, "the signature is too old" if (now - timestamp.to_i).abs > tolerance

      expected = secrets.map { |candidate| sign(body, candidate, timestamp) }
      matches = signatures.any? { |given| expected.any? { |wanted| OpenSSL.secure_compare(given, wanted) } }
      raise SignatureVerificationError, "the signature does not match the body" unless matches

      Resource.new(JSON.parse(body.dup.force_encoding(Encoding::UTF_8)))
    rescue JSON::ParserError
      raise SignatureVerificationError, "the body is not JSON"
    end

    # Signs a body as J-Wallet would, so you can test your webhook handler.
    def generate_test_header(body, secret, timestamp: Time.now.to_i)
      "t=#{timestamp},v1=#{sign(body, secret, timestamp)}"
    end

    def sign(body, secret, timestamp)
      OpenSSL::HMAC.hexdigest("SHA256", secret, "#{timestamp}.".b + body.b)
    end
    private_class_method :sign

    def parse(header)
      pairs = header.to_s.split(",").filter_map { |part| part.strip.split("=", 2) if part.include?("=") }
      timestamp = pairs.assoc("t")&.last
      signatures = pairs.filter_map { |key, value| value if key == "v1" }
      return [timestamp, signatures] if timestamp&.match?(/\A\d+\z/) && signatures.any?

      raise SignatureVerificationError, "the #{HEADER} header is missing or malformed"
    end
    private_class_method :parse
  end
end
