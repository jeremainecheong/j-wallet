# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the rewards pack.
    class RewardsService < Jwallet::Core::V1::RewardsService::Service
      include GrpcSupport

      # Program message field => column. 0 on the wire means not set.
      TERMS = { every: :every, reward_amount_minor: :reward_amount, percent_bps: :percent_bps,
                min_purchase_minor: :min_purchase, expiry_months: :expiry_months }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_rewards(request, _call)
        handle do
          found = ::Rewards.results(@db, request.merchant_id)
          money = ->(name) { V1::Money.new(amount_minor: found[name], currency: found[:currency]) }
          V1::GetRewardsResponse.new(
            program: program(found[:program]), **found.slice(:members, :returning_members, :visits, :unclaimed),
            weeks: weeks(found[:weeks]),
            **%i[outstanding sales repeat_sales cost fees_saved].to_h { [it, money.call(it)] }
          )
        end
      end

      def set_reward_program(request, _call)
        handle do
          asked = request.program or raise ArgumentError, "program is required"
          terms = TERMS.to_h { |field, column| [column, asked[field.to_s]] }
          %i[every reward_amount percent_bps].each { terms[it] = nil if terms[it].zero? }
          program(::Rewards.set_program(@db, merchant_id: request.merchant_id, actor: request.actor,
                                             terms: { kind: asked.kind, currency: asked.currency, **terms }))
        end
      end

      def end_reward_program(request, _call)
        handle do
          ::Rewards.end_program(@db, merchant_id: request.merchant_id)
          V1::EndRewardProgramResponse.new
        end
      end

      def list_buyer_rewards(request, _call)
        handle do
          V1::ListBuyerRewardsResponse.new(rewards: ::Rewards.standings(@db, request.buyer_id).map { standing(it) })
        end
      end

      def get_order_reward(request, _call)
        handle do
          found = offer(request)
          V1::GetOrderRewardResponse.new(reward: found && standing(found), usable_minor: found ? found["usable"] : 0,
                                         prepaid: paid_ahead(request))
        end
      end

      def get_earned_reward(request, _call)
        handle do
          buyer_id = request.buyer_id.empty? ? nil : request.buyer_id
          found = ::Rewards.earned_by(@db, order_id: request.order_id, buyer_id:) or
            raise GRPC::NotFound, "order #{request.order_id} earned nothing"
          earned(found)
        end
      end

      def claim_reward(request, _call)
        handle do
          order_id = request.order_id
          if request.buyer_id.empty?
            ::Rewards.keep_for(@db, order_id:, email: request.email)
            next V1::ClaimRewardResponse.new
          end
          V1::ClaimRewardResponse.new(reward: earned(::Rewards.claim(@db, order_id:, buyer_id: request.buyer_id)))
        rescue BuyerAccounts::InvalidRequest => e
          raise GRPC::InvalidArgument, e.message
        end
      end

      def expire_rewards(request, _call)
        handle do
          V1::ExpireRewardsResponse.new(expired: ::Rewards.expire(@db, limit: request.limit.zero? ? 200 : request.limit))
        end
      end

      private

      def offer(request)
        buyer_id = request.buyer_id
        return Till::Sales.reward(@db, code: request.till_sale_code, buyer_id:) unless request.till_sale_code.empty?
        return ::Rewards.for_link(@db, code: request.payment_link_code, buyer_id:) unless request.payment_link_code.empty?

        ::Rewards.for_order(@db, order_id: request.order_id, buyer_id:)
      end

      def paid_ahead(request)
        purchase = purchase(request) or return
        held = ::Prepaid.usable(@db, owner_id: request.buyer_id, **purchase.slice(:merchant_id, :currency))
        held += ::Prepaid.unclaimed_on(@db, purchase[:order_id]) if purchase[:order_id]
        V1::Money.new(amount_minor: held.sum { it[:balance] }, currency: purchase[:currency]) if held.any?
      end

      # What the buyer is about to pay, or nil when prepaid money cannot pay for it.
      def purchase(request)
        return Till::Sales.shop(@db, code: request.till_sale_code) unless request.till_sale_code.empty?
        return PaymentLinks.find_by_code!(@db, request.payment_link_code) unless request.payment_link_code.empty?

        order = Orders.find!(@db, request.order_id)
        return unless order[:status] == "CREATED" && ::Prepaid.accepted?(order)

        # Most orders have no prepaid money on them, and then there is nothing more to look up.
        order.merge(order_id: (order[:id] if order[:prepaid_amount].positive?))
      end

      def earned(found)
        V1::EarnedReward.new(
          merchant_name: found["merchant_name"], program: program(found["program"]),
          used_minor: found["used"].to_i, earned_minor: found["earned"], stamps_earned: found["stamps_earned"],
          stamps: found["stamps"].to_i, credit_minor: found["credit"].to_i, claim_until: timestamp(found["claim_until"])
        )
      end

      def program(row)
        return unless row

        V1::RewardProgram.new(id: row[:id], kind: row[:kind], currency: row[:currency], created_at: timestamp(row[:created_at]),
                              **TERMS.transform_values { row[it].to_i })
      end

      def standing(found)
        credit = V1::Money.new(amount_minor: found["credit"], currency: found["currency"])
        V1::BuyerReward.new(program: program(found["program"]), credit:, expires_at: timestamp(found["expires_at"]),
                            **found.slice("merchant_id", "merchant_name", "stamps", "visits"))
      end

      def weeks(rows)
        rows.map do |row|
          V1::RewardWeek.new(starts_on: row[:starts_on].iso8601, repeat_sales_minor: row[:repeat_sales], cost_minor: row[:cost])
        end
      end

      def timestamp(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
