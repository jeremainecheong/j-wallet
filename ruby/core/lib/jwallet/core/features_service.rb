# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the switches (packs/features).
    class FeaturesService < Jwallet::Core::V1::FeaturesService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_features(request, _call)
        handle do
          merchant_id = request.merchant_id unless request.merchant_id.empty?
          entries, may_act = ::Features.list(@db, token: token(request), merchant_id:)
          V1::ListFeaturesResponse.new(features: entries.map { feature(it) }, may_act:)
        end
      end

      def get_feature(request, _call)
        handle { page(::Features.open(@db, token: token(request), key: request.key)) }
      end

      def change_feature(request, _call)
        handle do
          page(::Features.change(@db, token: token(request), ip: request.staff&.ip, key: request.key, action: request.action,
                                      version: request.version.nonzero?, merchant_id: request.merchant_id,
                                      percentage: request.percentage, note: request.note))
        end
      end

      def get_missing_features(request, _call)
        handle do
          keys = ::Features.missing(request.merchant_id).reject(&:inside).map(&:key)
          V1::GetMissingFeaturesResponse.new(keys:)
        end
      end

      private

      def handle(&)
        super
      rescue Operators::Unauthenticated => e
        fail_with GRPC::Unauthenticated, e.message, "session_ended"
      rescue ::Features::NotAllowed => e
        fail_with GRPC::PermissionDenied, e.message, "role_not_allowed"
      rescue ::Features::Changed => e
        fail_with GRPC::Aborted, e.message, "switch_changed"
      end

      def token(request) = request.staff&.session_token.to_s

      def feature(entry)
        V1::Feature.new(**entry.feature.to_h.slice(:key, :name, :about, :off, :inside),
                        **entry.switch.to_h.slice(:stopped, :percentage, :version),
                        shops_on: entry.shops_on, shops_off: entry.shops_off, updated_at_unix: entry.updated_at.to_i,
                        on: entry.on || false, because: entry.because.to_s)
      end

      def page(found)
        changes = found.changes.map do |change|
          V1::FeatureChange.new(**change.to_h.except(:created_at).compact, created_at_unix: change.created_at.to_i)
        end
        V1::FeaturePage.new(feature: feature(found.entry), may_act: found.may_act,
                            shops: found.shops.map { V1::FeatureShop.new(**it.to_h) }, changes:)
      end
    end
  end
end
