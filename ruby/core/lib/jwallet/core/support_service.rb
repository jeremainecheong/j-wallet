# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for finding and helping one customer (packs/support).
    class SupportService < Jwallet::Core::V1::SupportService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def find_customers(request, _call)
        handle do
          matches, more = Support.find(@db, **staff(request), text: request.text)
          V1::FindCustomersResponse.new(matches: matches.map { match(it) }, more:)
        end
      end

      def get_customer(request, _call)
        handle { customer(Support.open(@db, **staff(request), **which(request))) }
      end

      def stop_product(request, _call)
        handle do
          customer(Support.stop(@db, token: staff(request).fetch(:token), **which(request), key: request.key,
                                     product: request.product, reason: request.reason, note: request.note))
        end
      end

      def allow_product(request, _call)
        handle do
          customer(Support.allow(@db, token: staff(request).fetch(:token), **which(request), stop_id: request.stop_id))
        end
      end

      private

      def handle(&)
        super
      rescue Operators::Unauthenticated => e
        fail_with GRPC::Unauthenticated, e.message, "session_ended"
      rescue Support::NotAllowed => e
        fail_with GRPC::PermissionDenied, e.message, "role_not_allowed"
      rescue Support::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Support::InvalidRequest, Identity::InvalidRequest, Onboarding::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      end

      def staff(request) = { token: request.staff&.session_token.to_s, ip: request.staff&.ip }
      def which(request) = { kind: request.customer&.kind.to_s, id: request.customer&.id.to_s }
      def ref(ref) = V1::CustomerRef.new(kind: ref.kind, id: ref.id)

      def match(found)
        V1::CustomerMatch.new(customer: ref(found.ref), name: found.name, email: found.email, stopped: found.stopped,
                              matched_on: found.matched_on, record: found.record && record(found.record))
      end

      def record(found)
        amount = found.amount_minor && V1::Money.new(amount_minor: found.amount_minor, currency: found.currency)
        V1::MatchedRecord.new(type: found.type, id: found.id, amount:)
      end

      def customer(found)
        V1::Customer.new(
          customer: ref(found.ref), joined_at_unix: found.joined_at.to_i, last_seen_at_unix: found.last_seen_at.to_i,
          balances: found.balances.map { |bucket, money| V1::CustomerBalance.new(bucket:, amount: to_proto(money)) },
          products: found.products.map { product(it) }, people: found.people.map { V1::CustomerPerson.new(**it.to_h) },
          **found.to_h.slice(:name, :email, :details_hidden, :may_act, :verification, :country, :mode)
        )
      end

      def product(found)
        stops = found.stops.map { |s| V1::ProductStop.new(**s.to_h.except(:stopped_at), stopped_at_unix: s.stopped_at.to_i) }
        V1::CustomerProduct.new(product: found.name, allowed: found.allowed, reasons: found.reasons, stops:)
      end
    end
  end
end
