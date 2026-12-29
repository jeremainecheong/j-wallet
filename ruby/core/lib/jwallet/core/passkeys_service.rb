# frozen_string_literal: true

# At boot, not on the first person to sign in.
require "forwardable"
require "webauthn"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for passkeys (packs/identity).
    class PasskeysService < Jwallet::Core::V1::PasskeysService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def start_passkey_setup(request, _call)
        passkey_errors { challenge(Passkeys.start_setup(@db, buyer_id: request.buyer_id)) }
      end

      def add_passkey(request, _call)
        passkey_errors { passkey(Passkeys.add(@db, **request.to_h)) }
      end

      def start_passkey_sign_in(request, _call)
        passkey_errors { challenge(Passkeys.start_sign_in(@db, buyer_id: buyer(request))) }
      end

      def verify_passkey(request, _call)
        passkey_errors do
          account = Passkeys.verify(@db, buyer_id: buyer(request), challenge_id: request.challenge_id,
                                         credential_json: request.credential_json)
          V1::VerifyPasskeyResponse.new(buyer_id: account.fetch("buyer_id"), email: account.fetch("email"))
        end
      end

      def list_passkeys(request, _call)
        passkey_errors { listed(Passkeys.list(@db, buyer_id: request.buyer_id)) }
      end

      def remove_passkey(request, _call)
        passkey_errors { listed(Passkeys.remove(@db, buyer_id: request.buyer_id, id: request.id)) }
      end

      private

      def buyer(request) = request.buyer_id.empty? ? nil : request.buyer_id
      def challenge(made) = V1::PasskeyChallenge.new(**made.transform_keys(&:to_sym))
      def listed(passkeys) = V1::ListPasskeysResponse.new(passkeys: passkeys.map { passkey(it) })

      def passkey(row)
        V1::Passkey.new(id: row["id"], name: row["name"], created_at_unix: row["created_at"].to_i,
                        last_used_at_unix: row["last_used_at"].to_i)
      end

      def passkey_errors(&)
        handle(&)
      rescue Passkeys::Refused => e
        fail_with GRPC::Unauthenticated, e.message, "passkey_refused"
      rescue Passkeys::Expired => e
        fail_with GRPC::Unauthenticated, e.message, "passkey_expired"
      rescue Passkeys::TooMany => e
        fail_with GRPC::FailedPrecondition, e.message, "too_many_passkeys"
      rescue BuyerAccounts::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      end
    end
  end
end
