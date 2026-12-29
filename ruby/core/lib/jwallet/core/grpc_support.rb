# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require "jwallet/webhook_dispatcher"
require_relative "../core"

module Jwallet
  module Core
    # Shared by the gRPC services: maps domain errors to status codes and
    # converts common messages.
    module GrpcSupport
      V1 = Jwallet::Core::V1
      INVALID_REQUESTS = [Wallet::InvalidRequest, Merchants::InvalidRequest, Orders::InvalidRequest, PaymentLinks::InvalidRequest,
                          Payments::InvalidRequest, Funds::InvalidRequest, Refunds::InvalidRequest, Catalog::InvalidRequest,
                          ::Rewards::InvalidRequest, ::Locations::InvalidRequest, ::Customers::InvalidRequest, ::Staff::InvalidRequest,
                          ::Tax::InvalidRequest, ::Store::InvalidRequest,
                          WebhookDispatcher::Endpoints::InvalidRequest, ArgumentError].freeze
      # Refusals whose code precondition_code decides.
      PRECONDITION_ERRORS = [Orders::NotPayable, Onboarding::NotEligible, Identity::LimitExceeded, Refunds::Disputed,
                             Merchants::LiveModeClosed, Merchants::TooManyKeys, ::Billing::LimitReached, ::Till::SaleClosed,
                             ::Rewards::Changed, ::Store::Refused, ::Customers::NotSendable, ::Staff::Refused].freeze

      private

      # Maps domain errors to gRPC status codes. Each status also carries a
      # stable machine-readable reason in the "error-code" trailer, which
      # edge_api turns into the error code of its REST response.
      def handle
        yield
      rescue Wallet::NotFound, Merchants::NotFound, Orders::NotFound, PaymentLinks::NotFound, Funds::NotFound, Payments::NotFound,
             Refunds::NotFound, ::Till::NotFound, Catalog::NotFound, ::Locations::NotFound, ::Staff::NotFound, ::Tax::NotFound,
             ::Store::NotFound, WebhookDispatcher::Endpoints::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Idempotency::KeyReused => e
        fail_with GRPC::InvalidArgument, e.message, "idempotency_key_reused"
      rescue *INVALID_REQUESTS => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue Merchants::Unauthenticated => e
        fail_with GRPC::Unauthenticated, e.message, "api_key_invalid"
      rescue WebhookDispatcher::Resend::NotAllowed => e
        fail_with GRPC::FailedPrecondition, e.message, "resend_not_allowed"
      rescue *PRECONDITION_ERRORS => e
        fail_with GRPC::FailedPrecondition, e.message, precondition_code(e)
      rescue Funds::InvalidState => e
        fail_with GRPC::FailedPrecondition, e.message, "hold_not_active"
      rescue Refunds::NotRefundable => e
        fail_with GRPC::FailedPrecondition, e.message, "payment_not_refundable"
      rescue Refunds::Conflict => e
        fail_with GRPC::FailedPrecondition, e.message, "refund_state_conflict"
      rescue Ledger::InsufficientFunds
        fail_with GRPC::FailedPrecondition, "insufficient funds", "insufficient_funds"
      rescue Jwallet::Shared::Db::RetriesExhausted
        # Nothing committed; the client may retry with the same idempotency key.
        fail_with GRPC::Aborted, "too much contention, retry with the same idempotency key", "contention"
      end

      def precondition_code(error)
        case error
        when Identity::LimitExceeded, ::Till::SaleClosed, ::Store::Refused, ::Customers::NotSendable, ::Staff::Refused
          error.code
        when Orders::SoldOut then "sold_out"
        when Onboarding::NotEligible then "merchant_not_eligible"
        when Refunds::Disputed then "payment_disputed"
        when Merchants::LiveModeClosed then "live_mode_unavailable"
        when ::Billing::LimitReached then "plan_limit_reached"
        when ::Rewards::Changed then "reward_changed"
        when Merchants::TooManyKeys then "too_many_api_keys"
        else "order_not_payable"
        end
      end

      # Timestamps to Ruby times and back. An unset one is nil.
      def time(stamp) = stamp && Time.at(stamp.seconds, stamp.nanos, :nsec)
      def moment(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)

      def time!(stamp, name) = time(stamp) || raise(ArgumentError, "#{name} is required")

      def fail_with(status_class, message, code)
        raise status_class.new(message, { "error-code" => code })
      end

      def idempotency(request)
        context = request.idempotency or raise ArgumentError, "idempotency context is required"
        { actor: context.actor, key: context.key }
      end

      def money(proto)
        raise ArgumentError, "amount is required" unless proto

        Jwallet::Shared::Money.new(amount_minor: proto.amount_minor, currency: proto.currency)
      end

      def to_proto(money) = V1::Money.new(amount_minor: money.amount_minor, currency: money.currency)
    end
  end
end
