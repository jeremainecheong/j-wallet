# frozen_string_literal: true

require "time"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the funds pack: merchant balances, holds and reserves.
    class FundsService < Jwallet::Core::V1::FundsService::Service
      include GrpcSupport

      KINDS = { HOLD_KIND_HOLD: "HOLD", HOLD_KIND_RESERVE: "RESERVE" }.freeze
      STATUSES = { HOLD_STATUS_ACTIVE: "ACTIVE", HOLD_STATUS_RELEASED: "RELEASED", HOLD_STATUS_CONSUMED: "CONSUMED" }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_merchant_balances(request, _call)
        handle do
          merchant_id = Funds.find_merchant!(@db, request.merchant_id)
          amounts = Placement.read(@db, merchant_id:) { |cluster| Funds.balances(cluster.db, merchant_id, request.currency) }
          proto = ->(amount) { V1::Money.new(amount_minor: amount, currency: request.currency) }
          V1::GetMerchantBalancesResponse.new(**amounts.transform_values(&proto))
        end
      end

      def place_hold(request, _call)
        handle do
          kind = KINDS.fetch(request.kind) { raise ArgumentError, "kind is required" }
          result = Funds.place_hold(@db, **idempotency(request),
                                         merchant_id: request.merchant_id, amount: money(request.amount), reason: request.reason,
                                         kind:, release_after: time(request.release_after))
          V1::PlaceHoldResponse.new(hold_id: result.fetch("hold_id"), journal_id: result.fetch("journal_id"))
        end
      end

      def release_hold(request, _call)
        handle do
          result = Funds.release_hold(@db, **idempotency(request), hold_id: request.hold_id)
          V1::ReleaseHoldResponse.new(hold_id: result.fetch("hold_id"), journal_id: result.fetch("journal_id"))
        end
      end

      def list_holds(request, _call)
        handle do
          merchant_id = Funds.find_merchant!(@db, request.merchant_id)
          holds = Funds.holds(@db, merchant_id:, currency: presence(request.currency), status: STATUSES[request.status])
          V1::ListHoldsResponse.new(holds: holds.map { |hold| hold_proto(hold) })
        end
      end

      def set_reserve_policy(request, _call)
        handle do
          result = Funds.set_reserve_policy(@db, **idempotency(request),
                                                 merchant_id: request.merchant_id, reserve_bps: request.reserve_bps,
                                                 reserve_days: request.reserve_days)
          V1::SetReservePolicyResponse.new(merchant_id: result.fetch("merchant_id"), reserve_bps: result.fetch("reserve_bps"),
                                           reserve_days: result.fetch("reserve_days"))
        end
      end

      def run_releases(request, _call)
        handle do
          raise ArgumentError, "currency is required" if request.currency.empty?
          raise ArgumentError, "settle_delay_seconds must not be negative" if request.settle_delay_seconds.negative?

          now = Time.now
          stop_at = Funds.clock + request.max_seconds if request.max_seconds.positive?
          # Holds first, and only once: they are a few, and the shops may take many calls.
          holds = request.after_merchant_id.empty? ? Funds.release_due(@db, now:, stop_at:) : 0
          result = Funds.release_all_pending(@db, currency: request.currency, as_of: now - request.settle_delay_seconds,
                                                  after: request.after_merchant_id[/.+/], stop_at:)
          release_elsewhere(result, request, now, stop_at) unless result.fetch("more")
          money_in = ->(amount) { V1::Money.new(amount_minor: amount, currency: request.currency) }
          V1::RunReleasesResponse.new(merchants_released: result.fetch("merchants"), holds_released: holds,
                                      released: money_in.call(result.fetch("amount_minor")),
                                      reserved: money_in.call(result.fetch("reserved_minor")),
                                      more: result.fetch("more"), last_merchant_id: result["last"].to_s)
        end
      end

      private

      # Adds what is released for shops on another cluster to `result`.
      def release_elsewhere(result, request, now, stop_at)
        Placement.each_other do |db|
          there = Funds.release_all_pending(db, currency: request.currency, as_of: now - request.settle_delay_seconds, stop_at:)
          %w[merchants amount_minor reserved_minor].each { result[it] += there.fetch(it) }
        end
      end

      def presence(value) = value.to_s.empty? ? nil : value

      def time(value)
        return nil if value.to_s.empty?

        Time.iso8601(value)
      rescue ArgumentError
        raise ArgumentError, "release_after must be an RFC 3339 time"
      end

      def hold_proto(hold)
        V1::Hold.new(id: hold["id"], merchant_id: hold["merchant_id"], kind: :"HOLD_KIND_#{hold['kind']}",
                     amount: V1::Money.new(amount_minor: hold["amount_minor"], currency: hold["currency"]),
                     reason: hold["reason"], status: :"HOLD_STATUS_#{hold['status']}",
                     reference_type: hold["reference_type"].to_s, reference_id: hold["reference_id"].to_s,
                     release_after: hold["release_after"]&.utc&.iso8601.to_s)
      end
    end
  end
end
