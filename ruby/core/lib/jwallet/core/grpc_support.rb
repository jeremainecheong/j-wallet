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
      PRECONDITION_CODES = {
        Orders::SoldOut => "sold_out", Orders::DiscountGone => "discount_gone", Orders::PriceChanged => "price_changed",
        ::Prepaid::Gone => "prepaid_gone",
        Onboarding::NotEligible => "merchant_not_eligible", Refunds::Disputed => "payment_disputed",
        Merchants::LiveModeClosed => "live_mode_unavailable", ::Billing::LimitReached => "plan_limit_reached",
        ::Rewards::Changed => "reward_changed", ::Rewards::NotClaimable => "reward_not_claimable",
        Merchants::TooManyKeys => "too_many_api_keys", ::Features::Off => "feature_off"
      }.freeze

      V1 = Jwallet::Core::V1
      NOT_FOUND = [Wallet::NotFound, Merchants::NotFound, Orders::NotFound, PaymentLinks::NotFound, Funds::NotFound,
                   Payments::NotFound, Refunds::NotFound, ::Till::NotFound, Catalog::NotFound, ::Locations::NotFound,
                   ::Staff::NotFound, ::Tax::NotFound, ::Store::NotFound, Discounts::NotFound, ::Invoices::NotFound,
                   ::Prepaid::NotFound, ::Deals::NotFound, ::GiftCards::NotFound, ::LedgerLog::NotFound, ::Receipts::NotFound,
                   ::Features::NotFound,
                   WebhookDispatcher::Endpoints::NotFound].freeze
      INVALID_REQUESTS = [Wallet::InvalidRequest, Merchants::InvalidRequest, Orders::InvalidRequest, PaymentLinks::InvalidRequest,
                          Payments::InvalidRequest, Funds::InvalidRequest, Refunds::InvalidRequest, Catalog::InvalidRequest,
                          ::Rewards::InvalidRequest, ::Locations::InvalidRequest, ::Customers::InvalidRequest, ::Staff::InvalidRequest,
                          ::Tax::InvalidRequest, Discounts::InvalidRequest, ::Store::InvalidRequest, ::Invoices::InvalidRequest,
                          ::Prepaid::InvalidRequest, ::Deals::InvalidRequest, ::GiftCards::InvalidRequest, ::Reports::InvalidRequest,
                          ::LedgerLog::InvalidRequest, ::Features::InvalidRequest,
                          WebhookDispatcher::Endpoints::InvalidRequest, ArgumentError].freeze
      # Refusals whose code precondition_code decides.
      PRECONDITION_ERRORS = [Orders::NotPayable, Onboarding::NotEligible, Identity::LimitExceeded, Refunds::Disputed,
                             Merchants::LiveModeClosed, Merchants::TooManyKeys, ::Billing::LimitReached, ::Till::SaleClosed,
                             ::Rewards::Changed, ::Rewards::NotClaimable, ::Store::Refused, ::Customers::NotSendable,
                             ::Staff::Refused, Discounts::Refused, ::Invoices::Refused, ::Risk::Refused,
                             ::Deals::Refused, ::GiftCards::Refused, ::Features::Off].freeze

      private

      # Maps domain errors to gRPC status codes. Each status also carries a
      # stable machine-readable reason in the "error-code" trailer, which
      # edge_api turns into the error code of its REST response.
      def handle
        yield
      rescue *NOT_FOUND => e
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
      rescue Placement::Moving, Merchants::Elsewhere, Placement::Unreachable => e
        not_just_now(e)
      rescue Jwallet::Shared::Db::RetriesExhausted => e
        too_much_contention(e)
      end

      # The shop is between two databases, or in one that does not answer.
      def not_just_now(error)
        silent = error.is_a?(Placement::Unreachable)
        fail_with GRPC::Unavailable, "#{silent ? 'a part of jwallet does not answer' : 'this shop is moving'}, " \
                                     "retry with the same idempotency key", silent ? "cell_down" : "shop_moving"
      end

      # Nothing committed; the client may retry with the same idempotency key.
      def too_much_contention(error)
        Telemetry.logger.warn(event: "database.contention", message: error.message.lines.first.strip)
        fail_with GRPC::Aborted, "too much contention, retry with the same idempotency key", "contention"
      end

      def precondition_code(error)
        case error
        when Identity::LimitExceeded, ::Till::SaleClosed, ::Store::Refused, ::Customers::NotSendable, ::Staff::Refused,
             Discounts::Refused, ::Invoices::Refused, ::Risk::Refused, ::Deals::Refused,
             ::GiftCards::Refused then error.code
        else PRECONDITION_CODES.find { |type, _| error.is_a?(type) }&.last || "order_not_payable"
        end
      end

      # Timestamps to Ruby times and back. An unset one is nil.
      def time(stamp) = stamp && Time.at(stamp.seconds, stamp.nanos, :nsec)
      def moment(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)

      def time!(stamp, name) = time(stamp) || raise(ArgumentError, "#{name} is required")

      # The ids of a LocationLimit; nil when there is none.
      def within(limit) = limit&.location_ids&.to_a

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
