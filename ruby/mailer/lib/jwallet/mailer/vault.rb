# frozen_string_literal: true

require "digest"
require "json"
require "openssl"

module Jwallet
  module Mailer
    # Encrypts the one-time codes and links waiting in the queue. Sign-in
    # codes are stored only as hashes elsewhere; without this the queue would
    # hold them in the clear. Bound to the email's dedupe key, so a value
    # cannot be moved to another row.
    module Vault
      IV_BYTES = 12
      TAG_BYTES = 16
      MIN_KEY_LENGTH = 32

      module_function

      def seal(secrets, context:, key: secret_key)
        cipher = OpenSSL::Cipher.new("aes-256-gcm").encrypt
        cipher.key = key
        iv = cipher.random_iv
        cipher.auth_data = context
        sealed = cipher.update(JSON.generate(secrets)) + cipher.final
        iv + cipher.auth_tag(TAG_BYTES) + sealed
      end

      def open(blob, context:, key: secret_key)
        cipher = OpenSSL::Cipher.new("aes-256-gcm").decrypt
        cipher.key = key
        cipher.iv = blob.byteslice(0, IV_BYTES)
        cipher.auth_tag = blob.byteslice(IV_BYTES, TAG_BYTES)
        cipher.auth_data = context
        JSON.parse(cipher.update(blob.byteslice((IV_BYTES + TAG_BYTES)..)) + cipher.final)
      end

      def secret_key(env = ENV)
        value = env["MAIL_SECRETS_KEY"].to_s
        if value.length < MIN_KEY_LENGTH
          raise ConfigurationError, "MAIL_SECRETS_KEY must be set to at least #{MIN_KEY_LENGTH} random characters"
        end

        Digest::SHA256.digest(value)
      end
    end
  end
end
