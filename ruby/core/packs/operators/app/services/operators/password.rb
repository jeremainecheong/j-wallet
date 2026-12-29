# frozen_string_literal: true

require "openssl"
require "securerandom"

module Operators
  # scrypt password hashes (about 32 MB and tens of milliseconds a guess).
  module Password
    COST = { N: 2**15, r: 8, p: 1, length: 32 }.freeze
    UNKNOWN_SALT = SecureRandom.bytes(16)

    module_function

    # Generated, never chosen: 24 characters is about 142 bits.
    def generate = SecureRandom.alphanumeric(24)

    def digest(password)
      salt = SecureRandom.bytes(16)
      [salt, hash(password, salt)]
    end

    # Spends the same time when there is no such operator (row nil), so
    # timing does not reveal who has an account.
    def match?(row, password)
      computed = hash(password.to_s, row ? row[:password_salt].to_s : UNKNOWN_SALT)
      !row.nil? && OpenSSL.fixed_length_secure_compare(row[:password_hash].to_s, computed)
    end

    def hash(password, salt) = OpenSSL::KDF.scrypt(password, salt:, **COST)
    private_class_method :hash
  end
end
