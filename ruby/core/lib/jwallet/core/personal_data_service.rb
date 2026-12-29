# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for a person's own data (packs/personal_data).
    class PersonalDataService < Jwallet::Core::V1::PersonalDataService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_personal_data(request, _call) = handle { standing(PersonalData.standing(@db, buyer_id: request.buyer_id)) }

      def start_personal_data_action(request, _call)
        handle do
          started = PersonalData.start_confirmation(@db, buyer_id: request.buyer_id, action: request.action)
          code = ENV["JWALLET_SHOW_SIGN_IN_CODES"] == "1" ? started.fetch("code") : ""
          V1::StartPersonalDataActionResponse.new(confirmation_id: started.fetch("sign_in_id"), code:,
                                                  expires_at_unix: started.fetch("expires_at").to_i)
        end
      end

      def download_personal_data(request, _call)
        handle { V1::DownloadPersonalDataResponse.new(file: PersonalData.download(@db, **request.to_h)) }
      end

      def schedule_account_deletion(request, _call)
        handle { standing(PersonalData.schedule_deletion(@db, **request.to_h)) }
      end

      def cancel_account_deletion(request, _call)
        handle { standing(PersonalData.cancel_deletion(@db, buyer_id: request.buyer_id)) }
      end

      def sweep_personal_data(_request, _call)
        handle do
          customers, errors = PersonalData.sweep(@db)
          # The class alone: a database message can quote the row.
          errors.each { GRPC.logger.error("account deletion failed: #{it.class}") }
          customers = customers.map { |deletion_id, id| { deletion_id:, stripe_customer_id: id } }
          V1::SweepPersonalDataResponse.new(customers: customers.map { V1::SweepPersonalDataResponse::Customer.new(**it) },
                                            failed: errors.size)
        end
      end

      def record_deleted_at_stripe(request, _call)
        handle do
          PersonalData.deleted_at_stripe(@db, deletion_id: request.deletion_id)
          V1::RecordDeletedAtStripeResponse.new
        end
      end

      def get_data_cleanup(request, _call)
        handle do
          found = PersonalData.overview(@db, token: staff(request)[:token])
          rules = found.rules.map do |rule|
            V1::DataCleanup::Rule.new(**rule.to_h.except(:ran_at), ran_at_unix: rule.ran_at.to_i)
          end
          V1::DataCleanup.new(**found.to_h, rules:)
        end
      end

      def look_up_deleted_account(request, _call)
        handle do
          V1::DeletedAccount.new(**PersonalData.kept_identity(@db, **staff(request), buyer_id: request.buyer_id,
                                                                                     reason: request.reason))
        end
      end

      private

      def handle(&)
        super
      rescue Operators::Unauthenticated => e
        fail_with GRPC::Unauthenticated, e.message, "session_ended"
      rescue BuyerAccounts::CodeInvalid => e
        fail_with GRPC::Unauthenticated, e.message, "code_invalid"
      rescue BuyerAccounts::CodeExpired => e
        fail_with GRPC::Unauthenticated, e.message, "code_expired"
      rescue BuyerAccounts::TooManyCodes => e
        fail_with GRPC::ResourceExhausted, e.message, "too_many_codes"
      rescue PersonalData::NotYet => e
        raise GRPC::FailedPrecondition.new(e.message, { "error-code" => "not_deletable", "blockers" => e.blockers.join(",") })
      rescue PersonalData::NotAllowed => e
        fail_with GRPC::PermissionDenied, e.message, "role_not_allowed"
      rescue PersonalData::NotFound, BuyerAccounts::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue PersonalData::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      end

      def staff(request) = { token: request.staff&.session_token.to_s, ip: request.staff&.ip }

      def standing(now) = V1::PersonalDataStanding.new(delete_at_unix: now.delete_at.to_i, blockers: now.blockers)
    end
  end
end
