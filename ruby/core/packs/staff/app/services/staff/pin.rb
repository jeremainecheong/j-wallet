# frozen_string_literal: true

require "openssl"
require "securerandom"

module Staff
  # scrypt hashes of the four digits, so a copy of the table does not hand them out.
  module Pin
    COST = { N: 2**14, r: 8, p: 1, length: 32 }.freeze

    module_function

    # The columns to store.
    def columns(pin)
      raise InvalidRequest, "a PIN is four digits" unless pin.to_s.match?(/\A\d{4}\z/)

      salt = SecureRandom.random_bytes(16)
      { pin_salt: Sequel.blob(salt), pin_hash: Sequel.blob(hash(pin, salt)), pin_misses: 0, pin_wait: nil }
    end

    def right?(row, pin) = OpenSSL.fixed_length_secure_compare(row[:pin_hash].to_s, hash(pin.to_s, row[:pin_salt].to_s))
    def hash(pin, salt) = OpenSSL::KDF.scrypt(pin, salt:, **COST)
    private_class_method :hash
  end
end
