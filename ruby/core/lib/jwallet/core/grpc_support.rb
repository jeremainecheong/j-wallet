# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require_relative "../core"

module Jwallet
  module Core
    # Shared by the gRPC services: maps domain errors to status codes and
    # converts common messages.
    module GrpcSupport
      V1 = Jwallet::Core::V1

      private

      def handle
        yield
      rescue Wallet::NotFound, Merchants::NotFound, Orders::NotFound, Onboarding::NotSubmitted => e
        raise GRPC::NotFound, e.message
      rescue Wallet::InvalidRequest, Merchants::InvalidRequest, Orders::InvalidRequest, Payments::InvalidRequest,
             Onboarding::InvalidRequest,
             Idempotency::KeyReused, ArgumentError => e
        raise GRPC::InvalidArgument, e.message
      rescue Orders::NotPayable, Onboarding::AlreadySubmitted, Onboarding::Conflict, Onboarding::NotEligible => e
        raise GRPC::FailedPrecondition, e.message
      rescue Ledger::InsufficientFunds
        raise GRPC::FailedPrecondition, "insufficient funds"
      rescue Jwallet::Shared::Db::RetriesExhausted
        # Nothing committed; the client may retry with the same idempotency key.
        raise GRPC::Aborted, "too much contention, retry with the same idempotency key"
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
