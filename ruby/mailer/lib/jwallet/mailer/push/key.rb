# frozen_string_literal: true

module Jwallet
  module Mailer
    module Push
      # The key push services know us by (VAPID, RFC 8292). A browser that says
      # yes ties its answer to the public half. The key is derived from
      # MAIL_SECRETS_KEY, so there is nothing more to create or keep; a new
      # secret means every device has to be asked again, which it does anyway,
      # because the devices' own keys are encrypted with it.
      module Key
        CURVE = "prime256v1"

        module_function

        def pair(secret = Vault.secret_key)
          @pairs ||= {}
          @pairs[secret] ||= derive(secret)
        end

        # What the browser is given: base64url of the 65 byte point.
        def public_key = [pair.public_key.to_octet_string(:uncompressed)].pack("m0").tr("+/", "-_").delete("=")

        def derive(secret)
          group = OpenSSL::PKey::EC::Group.new(CURVE)
          # 16 bytes more than the curve needs, so taking the remainder favours no key.
          bytes = OpenSSL::KDF.hkdf(secret, salt: "jwallet", info: "web push key", length: 48, hash: "SHA256")
          private_key = (OpenSSL::BN.new(bytes, 2) % (group.order - 1)) + 1
          point = group.generator.mul(private_key)
          OpenSSL::PKey::EC.new(OpenSSL::ASN1::Sequence([
                                                          OpenSSL::ASN1::Integer(1),
                                                          OpenSSL::ASN1::OctetString(private_key.to_s(2).rjust(32, "\0")),
                                                          OpenSSL::ASN1::ObjectId(CURVE, 0, :EXPLICIT),
                                                          OpenSSL::ASN1::BitString(point.to_octet_string(:uncompressed), 1,
                                                                                   :EXPLICIT)
                                                        ]).to_der)
        end
        private_class_method :derive
      end
    end
  end
end
