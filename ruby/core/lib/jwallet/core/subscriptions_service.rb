# frozen_string_literal: true

require_relative "grpc_support"
require_relative "attempt_proto"
require_relative "subscription_proto"

module Jwallet
  module Core
    # gRPC transport for subscriptions; see the subscriptions pack for the rules.
    class SubscriptionsService < Jwallet::Core::V1::SubscriptionsService::Service
      include GrpcSupport
      include AttemptProto
      include SubscriptionProto

      SUBS = ::Subscriptions
      PLANS = ::Subscriptions::Plans

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_subscription_plan(request, _call)
        answer do
          price = money(request.price)
          count = request.period_count.zero? ? 1 : request.period_count
          row = PLANS.create(@db, **idempotency(request), merchant_id: request.merchant_id, name: request.name,
                                                          description: request.description, amount: price.amount_minor,
                                                          currency: price.currency, period_unit: request.period_unit,
                                                          period_count: count, trial_days: request.trial_days,
                                                          included: included(request), switchable: request.switchable)
          V1::CreateSubscriptionPlanResponse.new(plan: own_plan(row))
        end
      end

      def get_subscription_plan(request, _call)
        answer do
          V1::GetSubscriptionPlanResponse.new(plan: own_plan(PLANS.find!(@db, merchant_id: request.merchant_id, id: request.id)))
        end
      end

      def list_subscription_plans(request, _call)
        answer do
          rows, has_more = PLANS.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                           starting_after: request.starting_after)
          counts = PLANS.head_counts(@db, rows.map { it[:id] })
          V1::ListSubscriptionPlansResponse.new(plans: rows.map { own_plan(it, counts[it[:id]]) }, has_more:)
        end
      end

      def update_subscription_plan(request, _call)
        answer do
          changes = %i[name description status switchable].to_h do |name|
            [name, (request.public_send(name) if request.public_send(:"has_#{name}?"))]
          end
          row = PLANS.update(@db, merchant_id: request.merchant_id, id: request.id, **changes)
          V1::UpdateSubscriptionPlanResponse.new(plan: own_plan(row))
        end
      end

      def list_subscriptions(request, _call)
        answer do
          rows, has_more = SUBS.list(@db, merchant_id: request.merchant_id, limit: request.limit, status: request.status,
                                          starting_after: request.starting_after, plan_id: request.plan_id)
          V1::ListSubscriptionsResponse.new(subscriptions: subscriptions_proto(rows), has_more:)
        end
      end

      def get_subscription_results(request, _call)
        answer do
          found = SUBS.results(@db, request.merchant_id)
          amounts = %i[monthly taken recovered].to_h { [it, V1::Money.new(amount_minor: found[it], currency: found[:currency])] }
          weeks = found[:weeks].map do |week|
            V1::SubscriptionWeek.new(starts_on: week[:starts_on].iso8601, taken_minor: week[:taken], payments: week[:payments])
          end
          V1::GetSubscriptionResultsResponse.new(**found.slice(:active, :trialing, :past_due, :paused, :joined, :left, :used),
                                                 **amounts, weeks:)
        end
      end

      def get_subscription(request, _call)
        answer do
          row = SUBS.find_for!(@db, request.id, **owner(request))
          V1::GetSubscriptionResponse.new(subscription: subscriptions_proto([row]).first,
                                          charges: charges_proto(SUBS.charges(@db, row[:id])),
                                          uses: uses_proto(SUBS.uses(@db, row[:id])))
        end
      end

      def change_subscription(request, _call)
        answer do
          id = SUBS.find_for!(@db, request.id, **owner(request))[:id]
          by = request.buyer_id.empty? ? "SHOP" : "BUYER"
          row = case request.change
                when :SUBSCRIPTION_CHANGE_CANCEL then SUBS.cancel(@db, id:, by:)
                when :SUBSCRIPTION_CHANGE_PAUSE then SUBS.pause(@db, id:, by:, months: request.months)
                when :SUBSCRIPTION_CHANGE_KEEP then SUBS.keep(@db, id:, by:)
                when :SUBSCRIPTION_CHANGE_CANCEL_NOW then SUBS.cancel(@db, id:, by:, at_once: shop_only!(by))
                else raise ArgumentError, "change is required"
                end
          V1::ChangeSubscriptionResponse.new(subscription: subscriptions_proto([row]).first)
        end
      end

      def use_subscription(request, _call)
        answer do
          id = SUBS.find_for!(@db, request.id, **owner(request))[:id]
          use = SUBS.use(@db, **idempotency(request), id:, by: request.buyer_id.empty? ? "SHOP" : "BUYER")
          V1::UseSubscriptionResponse.new(subscription: subscriptions_proto([SUBS.find!(@db, id)]).first,
                                          use: uses_proto([use]).first)
        end
      end

      def list_subscription_uses(request, _call)
        answer do
          merchant_id = Merchants.find!(@db, request.merchant_id)[:id]
          V1::ListSubscriptionUsesResponse.new(uses: uses_proto(SUBS.uses_today(@db, merchant_id)),
                                               offered: PLANS.usable?(@db, merchant_id))
        end
      end

      def undo_subscription_use(request, _call)
        answer do
          use = SUBS.undo_use(@db, id: request.id, merchant_id: request.merchant_id)
          V1::UndoSubscriptionUseResponse.new(use: uses_proto([use]).first)
        end
      end

      def get_subscription_offer(request, _call)
        answer do
          found = SUBS.offer(@db, code: request.code, buyer_id: presence(request.buyer_id))
          plan = found[:plan]
          V1::GetSubscriptionOfferResponse.new(
            plan: plan_proto(plan), merchant_name: Merchants.find!(@db, plan[:merchant_id])[:name], subscription_id: found[:mine],
            due_today: V1::Money.new(amount_minor: found[:due_today], currency: plan[:currency]),
            joinable: found[:open], trial: found[:trial],
            first_charge_at: timestamp(found[:first_charge_at]), next_charge_at: timestamp(found[:next_charge_at])
          )
        end
      end

      def start_subscription(request, _call)
        answer do
          done = SUBS.join(@db, **idempotency(request), plan_id: request.plan_id, buyer_id: request.buyer_id,
                                                        method: request.pay_with, card_id: presence(request.card_id),
                                                        due_today: request.due_today_minor)
          V1::StartSubscriptionResponse.new(**paid(done))
        end
      end

      def list_buyer_subscriptions(request, _call)
        answer do
          V1::ListBuyerSubscriptionsResponse.new(subscriptions: subscriptions_proto(SUBS.of_buyer(@db, request.buyer_id)))
        end
      end

      def set_subscription_payment(request, _call)
        answer do
          id = SUBS.find_for!(@db, request.id, buyer_id: request.buyer_id)[:id]
          row = SUBS.pay_with(@db, id:, method: request.pay_with, card_id: presence(request.card_id))
          V1::SetSubscriptionPaymentResponse.new(subscription: subscriptions_proto([row]).first)
        end
      end

      def pay_subscription(request, _call)
        answer do
          done = SUBS.pay(@db, **idempotency(request), id: request.id, buyer_id: request.buyer_id, amount: request.amount_minor)
          V1::PaySubscriptionResponse.new(**paid(done))
        end
      end

      def list_subscription_switches(request, _call)
        answer do
          row = SUBS.find_for!(@db, request.id, buyer_id: request.buyer_id)
          V1::ListSubscriptionSwitchesResponse.new(switches: SUBS.switches(@db, row).map { switch_proto(**it) })
        end
      end

      def switch_subscription(request, _call)
        answer do
          done = SUBS.switch(@db, **idempotency(request), id: request.id, buyer_id: request.buyer_id, plan_id: request.plan_id,
                                                          at: request.when, due_today: request.due_today_minor)
          V1::SwitchSubscriptionResponse.new(**paid(done))
        end
      end

      def run_subscriptions(request, _call)
        answer do
          lanes = [request.lanes, 1].max
          raise ArgumentError, "lane must be below lanes" unless request.lane.between?(0, lanes - 1)

          done = SUBS.run(@db, limit: request.limit.zero? ? 100 : request.limit, lane: request.lane, lanes:)
          done[:set_aside].each do |id, error|
            Telemetry.logger.error(event: "subscription.set_aside", subscription_id: id, error: error.class.name,
                                   message: error.message)
          end
          V1::RunSubscriptionsResponse.new(due: done[:due], set_aside: done[:set_aside].size,
                                           attempts: done[:attempts].map { attempt_proto(it) })
        end
      end

      private

      def answer(&)
        handle(&)
      rescue SUBS::NotFound, BuyerAccounts::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue SUBS::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue SUBS::Refused => e
        fail_with GRPC::FailedPrecondition, e.message, "subscription_#{e.code}"
      end

      def included(request)
        return if request.includes.empty?

        { includes: request.includes, includes_count: request.includes_count, includes_every: request.includes_every }
      end

      # Whose subscription it must be: exactly one side.
      def owner(request)
        given = { merchant_id: request.merchant_id, buyer_id: request.buyer_id }.reject { |_, id| id.empty? }
        raise ArgumentError, "give a merchant_id or a buyer_id" unless given.one?

        given
      end

      def shop_only!(by) = by == "SHOP" || raise(ArgumentError, "only the shop can end it at once")

      def paid(done)
        { subscription: subscriptions_proto([SUBS.find!(@db, done["subscription_id"])]).first,
          attempt: done["attempt"] && attempt_proto(done["attempt"]) }
      end

      def presence(value) = value.empty? ? nil : value
    end
  end
end
