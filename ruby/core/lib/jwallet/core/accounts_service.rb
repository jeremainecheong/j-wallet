# frozen_string_literal: true

require "json"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for team accounts (packs/accounts).
    class AccountsService < Jwallet::Core::V1::AccountsService::Service
      include GrpcSupport

      STATUSES = {
        Accounts::InvalidRequest => GRPC::InvalidArgument, Accounts::NotFound => GRPC::NotFound,
        Accounts::NotAllowed => GRPC::PermissionDenied, Accounts::Conflict => GRPC::FailedPrecondition,
        Accounts::Unauthenticated => GRPC::Unauthenticated, Accounts::RateLimited => GRPC::ResourceExhausted,
        Accounts::SignIn::CodeInvalid => GRPC::Unauthenticated, Accounts::SignIn::CodeExpired => GRPC::Unauthenticated
      }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def start_team_sign_in(request, _call)
        handle do
          result = Accounts::SignIn.start(@db, email: request.email)
          V1::StartSignInResponse.new(sign_in_id: result["sign_in_id"], code: result["code"],
                                      expires_at_unix: result["expires_at"].to_i)
        end
      end

      def verify_team_sign_in(request, _call)
        handle do
          result = Accounts::SignIn.verify(@db, sign_in_id: request.sign_in_id, code: request.code,
                                                user_agent: request.user_agent, ip: request.ip)
          V1::VerifyTeamSignInResponse.new(user: build(V1::TeamUser, result["user"]), created: result["created"],
                                           token: result["token"], expires_at_unix: result["expires_at"].to_i)
        end
      end

      def authenticate_session(request, _call)
        handle do
          result = Accounts::Sessions.authenticate(@db, token: request.token, merchant_id: request.merchant_id)
          V1::AuthenticateSessionResponse.new(session_id: result["session_id"], user: build(V1::TeamUser, result["user"]),
                                              access: result["access"] && build(V1::MerchantAccess, result["access"]))
        end
      end

      def list_sessions(request, _call)
        handle do
          sessions = Accounts::Sessions.list(@db, user_id: request.user_id)
          V1::ListSessionsResponse.new(sessions: sessions.map { build(V1::TeamSession, it) })
        end
      end

      def revoke_session(request, _call)
        session_id = request.session_id.empty? ? nil : request.session_id
        done { Accounts::Sessions.revoke(@db, user_id: request.user_id, session_id:) }
      end

      def get_profile(request, _call)
        handle do
          profile = Accounts::Users.profile(@db, user_id: request.user_id)
          V1::Profile.new(user: build(V1::TeamUser, profile["user"]),
                          organisations: profile["organisations"].map { build(V1::Organisation, it) },
                          invites: profile["invites"].map { invite(it) })
        end
      end

      def rename_user(request, _call)
        handle { build(V1::TeamUser, Accounts::Users.rename(@db, user_id: request.user_id, name: request.name)) }
      end

      def create_organisation(request, _call)
        handle do
          build(V1::Organisation, Accounts::Organisations.create(@db, user_id: request.user_id, name: request.name,
                                                                      key: request.idempotency_key))
        end
      end

      def rename_organisation(request, _call)
        handle { build(V1::Organisation, Accounts::Organisations.rename(@db, **actor(request.actor), name: request.name)) }
      end

      def get_team(request, _call)
        handle do
          who = actor(request)
          V1::Team.new(members: Accounts::Members.list(@db, **who).map { build(V1::Member, it) },
                       invites: Accounts::Invites.list(@db, **who).map { invite(it) })
        end
      end

      def change_member_role(request, _call)
        done do
          Accounts::Members.change_role(@db, **actor(request.actor), member_id: request.member_id, role: request.role,
                                                                     location_ids: within(request.within))
        end
      end

      def remove_member(request, _call)
        done { Accounts::Members.remove(@db, **actor(request.actor), member_id: request.member_id) }
      end

      def create_invite(request, _call)
        handle do
          result = Accounts::Invites.create(@db, **actor(request.actor), email: request.email, role: request.role,
                                                                         location_ids: within(request.within))
          V1::CreateInviteResponse.new(invite: invite(result), token: result["token"])
        end
      end

      def revoke_invite(request, _call)
        done { Accounts::Invites.revoke(@db, **actor(request.actor), invite_id: request.invite_id) }
      end

      def preview_invite(request, _call)
        handle { invite(Accounts::Invites.preview(@db, token: request.token)) }
      end

      def accept_invite(request, _call)
        handle do
          build(V1::Organisation, Accounts::Invites.accept(@db, user_id: request.user_id, invite_id: request.invite_id))
        end
      end

      def list_team_api_keys(request, _call)
        handle do
          keys = Accounts::ApiKeys.list(@db, **scope(request))
          V1::ListTeamApiKeysResponse.new(api_keys: keys.map { build(V1::TeamApiKey, it) })
        end
      end

      def create_team_api_key(request, _call)
        handle do
          key = Accounts::ApiKeys.create(@db, **scope(request.scope), name: request.name)
          V1::CreateApiKeyResult.new(**key.transform_keys(&:to_sym))
        end
      end

      def roll_team_api_key(request, _call)
        handle do
          key = Accounts::ApiKeys.roll(@db, **scope(request.scope), api_key_id: request.api_key_id,
                                                                    grace_seconds: request.grace_seconds)
          V1::CreateApiKeyResult.new(**key.transform_keys(&:to_sym))
        end
      end

      def revoke_team_api_key(request, _call)
        handle do
          sha = Accounts::ApiKeys.revoke(@db, **scope(request.scope), api_key_id: request.api_key_id)
          V1::RevokeTeamApiKeyResponse.new(secret_sha256: sha)
        end
      end

      def list_audit_events(request, _call)
        handle do
          events, has_more = Accounts::Audit.list(@db, **actor(request.actor), limit: request.limit, before: request.before)
          V1::ListAuditEventsResponse.new(events: events.map { build(V1::AuditEvent, it) }, has_more:)
        end
      end

      def record_audit_event(request, _call)
        done do
          detail = JSON.parse(request.detail_json.empty? ? "{}" : request.detail_json)
          Accounts::Audit.record(@db, **actor(request.actor), action: request.action, target: request.target, detail:)
        rescue JSON::ParserError
          raise ArgumentError, "detail_json is not valid JSON"
        end
      end

      private

      # Team account errors carry their own code; the rest is shared.
      def handle(&)
        super
      rescue Accounts::Error => e
        fail_with STATUSES.fetch(e.class), e.message, e.code
      end

      def done
        handle do
          yield
          V1::AccountsEmpty.new
        end
      end

      def actor(proto)
        raise ArgumentError, "actor is required" unless proto

        { user_id: proto.user_id, organisation_id: proto.organisation_id }
      end

      def scope(proto)
        raise ArgumentError, "scope is required" unless proto

        { **actor(proto.actor), merchant_id: proto.merchant_id }
      end

      # A message from a hash with the same field names. Times become the
      # message's *_unix fields, location_ids its within, and nils its defaults.
      def build(message, hash)
        fields = hash.compact.to_h do |name, value|
          next [:within, V1::LocationLimit.new(location_ids: value)] if name == "location_ids"

          value.is_a?(Time) ? [:"#{name}_unix", value.to_i] : [name.to_sym, value]
        end
        message.new(**fields)
      end

      def invite(hash)
        build(V1::Invite, hash.except("organisation", "token").merge("organisation_name" => hash["organisation"]))
      end
    end
  end
end
