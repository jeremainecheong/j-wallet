# frozen_string_literal: true

require "openssl"
require "securerandom"

module Jwallet
  module Shared
    # Encrypts single database fields (AES-256-GCM), so a database dump alone
    # does not reveal them. Each value names the key that encrypted it:
    #
    #   JWALLET_FIELD_KEYS="k2:<64 hex chars>,k1:<64 hex chars>"
    #
    # New values use the first key and any listed key can decrypt, so a key is
    # rotated by putting a new one in front. Generate one with
    # `openssl rand -hex 32`.
    #
    # context says what the value is ("operators.totp_secret:<id>"). It is
    # authenticated, not stored: a ciphertext copied to another row or column
    # does not decrypt.
    class FieldCipher
      class Misconfigured < StandardError; end
      class Undecryptable < StandardError; end

      PREFIX = "enc1"
      IV_BYTES = 12
      TAG_BYTES = 16

      def self.default = @default ||= from_env("JWALLET_FIELD_KEYS")

      def self.from_env(name)
        new(ENV.fetch(name, ""))
      rescue Misconfigured => e
        raise Misconfigured, "#{name}: #{e.message}"
      end

      # Specs swap in a cipher with a throwaway key.
      class << self
        attr_writer :default
      end

      def self.encrypted?(value) = value.to_s.start_with?("#{PREFIX}.")

      def initialize(keys)
        @keys = keys.to_s.split(",").to_h do |entry|
          id, hex = entry.strip.split(":", 2)
          unless id.to_s.match?(/\A\w+\z/) && hex.to_s.match?(/\A\h{64}\z/)
            raise Misconfigured, "keys must look like k1:<64 hex characters>"
          end

          [id, [hex].pack("H*")]
        end
        raise Misconfigured, "no keys are set" if @keys.empty?
      end

      # Whether value is encrypted with the key new values use.
      def current?(value) = value.to_s.start_with?("#{PREFIX}.#{@keys.first.first}.")

      # Reads a column that held plain text before it was encrypted. Rows
      # core/bin/encrypt-fields has not reached yet come back as they are.
      def read(value, context:) = value && self.class.encrypted?(value) ? decrypt(value, context:) : value

      def encrypt(plaintext, context:)
        id, key = @keys.first
        cipher = OpenSSL::Cipher.new("aes-256-gcm").encrypt
        cipher.key = key
        cipher.iv = iv = SecureRandom.bytes(IV_BYTES)
        cipher.auth_data = context
        sealed = cipher.update(plaintext) + cipher.final
        "#{PREFIX}.#{id}.#{[iv + cipher.auth_tag(TAG_BYTES) + sealed].pack('m0')}"
      end

      def decrypt(value, context:)
        prefix, id, body = value.to_s.split(".", 3)
        raise Undecryptable, "not an encrypted field" unless prefix == PREFIX && body

        unseal(@keys.fetch(id) { raise Undecryptable, "no key named #{id}" }, body.unpack1("m0"), context)
      rescue OpenSSL::Cipher::CipherError, ArgumentError
        raise Undecryptable, "field does not decrypt for this context"
      end

      # A separate key for another purpose from each listed key, newest first:
      # {key id => key}.
      def derive(label) = @keys.transform_values { |key| OpenSSL::HMAC.digest("SHA256", key, label) }

      private

      def unseal(key, bytes, context)
        raise Undecryptable, "field is truncated" if bytes.bytesize <= IV_BYTES + TAG_BYTES

        cipher = OpenSSL::Cipher.new("aes-256-gcm").decrypt
        cipher.key = key
        cipher.iv = bytes.byteslice(0, IV_BYTES)
        cipher.auth_tag = bytes.byteslice(IV_BYTES, TAG_BYTES)
        cipher.auth_data = context
        (cipher.update(bytes.byteslice((IV_BYTES + TAG_BYTES)..)) + cipher.final).force_encoding(Encoding::UTF_8)
      end
    end
  end
end
