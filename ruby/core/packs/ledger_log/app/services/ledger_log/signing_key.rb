# frozen_string_literal: true

require "base64"
require "openssl"

module LedgerLog
  # Signs what the log says about itself.
  #
  # The text and the signature follow c2sp.org/tlog-checkpoint and
  # c2sp.org/signed-note, so tools made for other logs can read them. The key
  # is ECDSA on P-256 because every browser can check it, and because the same
  # signature is what a public log (Rekor) takes as an entry.
  class SigningKey
    ENV_NAME = "LEDGER_LOG_KEY"
    TYPE = "\x02".b
    ORDER = OpenSSL::PKey::EC::Group.new("prime256v1").order

    # nil where nobody set a key: that installation keeps no log.
    def self.from_env(env = ENV)
      seed = env[ENV_NAME].to_s
      return if seed.empty?
      raise ArgumentError, "#{ENV_NAME} must be 64 hexadecimal digits (openssl rand -hex 32)" unless seed.match?(/\A\h{64}\z/)

      new([seed].pack("H*"))
    end

    # The private key is worked out from 32 random bytes, so it is made and
    # kept like jwallet's other secrets.
    def initialize(seed)
      wide = OpenSSL::Digest::SHA512.digest("jwallet ledger log".b + seed)
      number = (OpenSSL::BN.new(wide, 2) % (ORDER - 1)) + 1
      point = OpenSSL::PKey::EC::Group.new("prime256v1").generator.mul(number)
      @key = OpenSSL::PKey.read(OpenSSL::ASN1::Sequence([
                                                          OpenSSL::ASN1::Integer(1),
                                                          OpenSSL::ASN1::OctetString(number.to_s(2).rjust(32, "\x00")),
                                                          OpenSSL::ASN1::ObjectId("prime256v1", 0, :EXPLICIT),
                                                          OpenSSL::ASN1::BitString(point.to_octet_string(:uncompressed), 1,
                                                                                   :EXPLICIT)
                                                        ]).to_der)
    end

    # SubjectPublicKeyInfo, DER.
    def public_der = @public_der ||= @key.public_to_der

    # The signed statement that the log's first size entries have this root.
    def checkpoint(origin, size, root)
      text = "#{origin}\n#{size}\n#{Base64.strict_encode64(root)}\n"
      signature = @key.sign("SHA256", text)
      "#{text}\n\u2014 #{origin} #{Base64.strict_encode64(OpenSSL::Digest::SHA256.digest(public_der)[0, 4] + signature)}\n"
    end
  end
end
