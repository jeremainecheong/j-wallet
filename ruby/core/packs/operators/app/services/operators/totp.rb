# frozen_string_literal: true

require "openssl"
require "securerandom"
require "uri"

module Operators
  # Authenticator app codes (RFC 6238: SHA-1, six digits, 30-second steps).
  module Totp
    STEP = 30
    DRIFT = 1 # steps accepted either side of now, for clocks that disagree
    ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"

    module_function

    def generate_secret = SecureRandom.bytes(20)

    # What an authenticator app scans or imports.
    def uri(secret, email:)
      "otpauth://totp/#{URI.encode_uri_component("jwallet ops:#{email}")}?secret=#{base32(secret)}&issuer=jwallet%20ops"
    end

    def code(secret, step)
      digest = OpenSSL::HMAC.digest("SHA1", secret, [step].pack("Q>"))
      offset = digest.getbyte(-1) & 0x0f
      format("%06d", (digest.byteslice(offset, 4).unpack1("N") & 0x7fffffff) % 1_000_000)
    end

    # The time step the code belongs to, or nil. Steps up to last_step are
    # spent, so a code seen over someone's shoulder cannot be used again.
    def matching_step(secret, code, last_step:, now: Time.now)
      return unless code.to_s.match?(/\A\d{6}\z/)

      current = now.to_i / STEP
      ((current - DRIFT)..(current + DRIFT)).find do |step|
        step > last_step && OpenSSL.fixed_length_secure_compare(code(secret, step), code)
      end
    end

    def base32(bytes)
      bytes.unpack1("B*").scan(/.{1,5}/).map { |bits| ALPHABET[bits.ljust(5, "0").to_i(2)] }.join
    end
    private_class_method :base32
  end
end
