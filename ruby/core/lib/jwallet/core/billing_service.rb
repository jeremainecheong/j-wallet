# frozen_string_literal: true

require "json"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the billing pack.
    class BillingService < Jwallet::Core::V1::BillingService::Service
      include GrpcSupport

      RATE_FIELDS = %w[card_fee_bps card_fee_fixed wallet_fee_bps wallet_fee_fixed].freeze
      ENDPOINTS = Jwallet::WebhookDispatcher::Endpoints

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_plans(_request, _call)
        handle { V1::ListPlansResponse.new(plans: ::Billing.plans(@db).map { plan(it) }) }
      end

      def get_billing(request, _call)
        handle do
          billing(::Billing.overview(@db, request.merchant_id, used: used(request.merchant_id)))
        end
      end

      def list_billing_invoices(request, _call)
        handle do
          limit = request.limit.zero? ? 12 : request.limit
          V1::ListBillingInvoicesResponse.new(
            invoices: ::Billing.invoices(@db, request.merchant_id, limit:).map { invoice(it) }
          )
        end
      end

      def set_merchant_rates(request, _call)
        handle do
          raise ArgumentError, "actor is required" if request.actor.empty?

          args = { actor: request.actor, merchant_id: request.merchant_id, reason: request.reason }
          result = if request.rates
                     ::Billing.set_custom_rates(@db, **args, rates: RATE_FIELDS.to_h { [it, request.rates[it]] })
                   else
                     ::Billing.clear_custom_rates(@db, **args)
                   end
          rates(result)
        end
      end

      def get_plan_change(request, _call)
        handle do
          change = ::Billing.plan_change(@db, account_id: request.account_id, plan_code: request.plan_code)
          change["email"] ||= owner_email(request.account_id)
          plans = change.slice("plan", "current_plan").transform_values { V1::StripePlan.new(**it) }
          V1::PlanChange.new(**change.compact, **plans)
        end
      end

      def get_merchant_rates(request, _call) = handle { rates(::Billing.rates(@db, request.merchant_id)) }

      def get_billing_refs(request, _call) = handle { refs(::Billing.stripe_refs(@db, request.account_id)) }

      def record_billing_customer(request, _call)
        handle do
          refs(::Billing.record_customer(@db, account_id: request.account_id, stripe_customer_id: request.stripe_customer_id))
        end
      end

      def record_checkout_session(request, _call)
        handle do
          refs(::Billing.record_checkout(@db, account_id: request.account_id, checkout_session_id: request.checkout_session_id))
        end
      end

      def apply_subscription_snapshot(request, _call) = apply(:apply_subscription, request)
      def apply_invoice_snapshot(request, _call) = apply(:apply_invoice, request)

      def list_usage_charges(request, _call)
        handle do
          charges = ::Billing.usage_charges(@db, request.account_id).map { V1::UsageCharge.new(**it) }
          V1::ListUsageChargesResponse.new(charges:)
        end
      end

      def record_usage_charge(request, _call)
        handle do
          ::Billing.record_usage_charge(@db, period_id: request.period_id, stripe_invoice_item_id: request.stripe_invoice_item_id)
          V1::RecordUsageChargeResponse.new
        end
      end

      def list_accounts_to_sync(_request, _call)
        handle { V1::ListAccountsToSyncResponse.new(account_ids: ::Billing.accounts_to_sync(@db)) }
      end

      def roll_up_usage(request, _call)
        handle do
          limit = request.limit.zero? ? 100 : request.limit
          V1::RollUpUsageResponse.new(merchants: ::Billing.roll_up_usage(@db, limit:))
        end
      end

      private

      # Billing errors first, then the shared mapping in GrpcSupport.
      def handle(&)
        super
      rescue ::Billing::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue ::Billing::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue ::Billing::Conflict => e
        fail_with GRPC::FailedPrecondition, e.message, "billing_state_conflict"
      end

      def apply(method, request)
        handle do
          state = ::Billing.public_send(method, @db, snapshot: JSON.parse(request.snapshot_json),
                                                     observed_at: request.observed_at)
          state = (state || {}).slice("account_id", "plan", "subscription_status", "has_usage_to_bill").compact
          V1::BillingState.new(**state)
        rescue JSON::ParserError
          raise ArgumentError, "snapshot_json is not valid JSON"
        end
      end

      # Places taken in the limits that other modules count.
      def used(merchant_id)
        organisation_id = Merchants.find!(@db, merchant_id)[:organisation_id]
        { "webhook_endpoints" => ENDPOINTS.active_count(@db, merchant_id:),
          "team_members" => (Accounts::Members.places_taken(@db, organisation_id:) if organisation_id) }
      end

      # Until a business gives a support address, invoices go to its owner.
      def owner_email(account_id)
        Accounts.notification_emails(@db, merchant_id: ::Billing.merchant_ids(@db, account_id).first).first
      end

      def refs(refs) = V1::BillingRefs.new(**refs.compact)

      def billing(overview)
        V1::Billing.new(
          **overview.slice("account_id", "status", "custom_rates", "has_customer").compact,
          plan: plan(overview["plan"]), pending_plan: overview["pending_plan"] && plan(overview["pending_plan"]),
          current_period_start: timestamp(overview["current_period_start"]),
          current_period_end: timestamp(overview["current_period_end"]),
          rates: rates(overview["rates"]), card: overview["card"] && V1::BillingCard.new(**overview["card"].compact),
          usage: usage(overview["usage"], overview["plan"]["currency"]),
          limits: overview["limits"].map { V1::PlanLimit.new(**it.compact) }
        )
      end

      def plan(plan)
        currency = plan["currency"]
        V1::Plan.new(**plan.slice("code", "version", "name", "description", "limits"),
                     **plan.slice("included_payments").compact,
                     monthly_price: amount(plan["monthly_price"], currency),
                     overage_price: amount(plan["overage_price"], currency), rates: rates(plan))
      end

      def usage(usage, currency)
        V1::Usage.new(
          from: timestamp(usage["from"]), to: timestamp(usage["to"]), payments: usage["payments"],
          volume: amount(usage["volume"], currency), fees: amount(usage["fees"], currency),
          **{ included_payments: usage["included"] }.compact, overage_payments: usage["overage_payments"],
          overage_amount: amount(usage["overage_amount"], currency),
          days: usage["days"].map { V1::UsageDay.new(day: it["day"].iso8601, payments: it["payments"], volume_minor: it["volume"]) }
        )
      end

      def invoice(invoice)
        amounts = %w[amount_due amount_paid].to_h { [it, amount(invoice[it], invoice["currency"])] }
        times = %w[issued_at paid_at next_attempt_at].to_h { [it, timestamp(invoice[it])] }
        V1::BillingInvoice.new(**invoice.slice("id", "number", "status", "description", "hosted_url", "pdf_url").compact,
                               **amounts, **times)
      end

      def rates(source)
        V1::Rates.new(**source.slice("card_fee_bps", "card_fee_fixed", "wallet_fee_bps", "wallet_fee_fixed"))
      end

      def amount(minor, currency) = V1::Money.new(amount_minor: minor, currency:)

      def timestamp(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
