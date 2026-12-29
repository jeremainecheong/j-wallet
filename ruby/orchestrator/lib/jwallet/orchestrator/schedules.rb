# frozen_string_literal: true

require "temporalio/client"
require "temporalio/error"
require_relative "../orchestrator"
require_relative "workflows/ledger_integrity"
require_relative "funds"
require_relative "workflows/stripe_match"
require_relative "workflows/card_payment_sweep"
require_relative "workflows/refund_sweep"
require_relative "payouts/schedule_workflow"
require_relative "billing"

module Jwallet
  module Orchestrator
    # Temporal schedules owned by the orchestrator. Applying them is
    # idempotent: a schedule that exists is updated to match.
    module Schedules
      Schedule = Temporalio::Client::Schedule

      module_function

      def definitions(ledger_integrity_every: Float(ENV.fetch("LEDGER_INTEGRITY_EVERY_SECONDS", "3600")),
                      fund_releases_every: Float(ENV.fetch("FUND_RELEASES_EVERY_SECONDS", "3600")),
                      settle_delay_seconds: Integer(ENV.fetch("FUNDS_SETTLE_DELAY_SECONDS", "0")),
                      payouts_cron: ENV.fetch("PAYOUTS_CRON", "0 2 * * *"),
                      payout_minimum_minor: Integer(ENV.fetch("PAYOUT_MINIMUM_MINOR", "100")),
                      stripe_match_every: Float(ENV.fetch("STRIPE_MATCH_EVERY_SECONDS", "3600")))
        {
          # Never run two checks at once; a slow check makes the next one skip.
          "ledger-integrity" => interval(Workflows::LedgerIntegrity, ledger_integrity_every, id: "ledger-integrity"),
          # Moves settled pending funds to available and releases due
          # reserves, ahead of the daily payout run.
          "fund-releases" => interval(Funds::ReleaseWorkflow, fund_releases_every, id: "fund-releases", args: [
                                        { "currency" => "USD", "settle_delay_seconds" => settle_delay_seconds }
                                      ]),
          # J-Wallet, not Stripe, decides when merchants are paid: connected
          # accounts use manual payouts (ADR 0006). Cron times are UTC.
          "daily-payouts" => Schedule.new(
            action: Schedule::Action::StartWorkflow.new(
              Payouts::PayoutScheduleWorkflow, { "currency" => "USD", "minimum_minor" => payout_minimum_minor },
              id: "payout-schedule", task_queue: TASK_QUEUE
            ),
            spec: Schedule::Spec.new(cron_expressions: [payouts_cron]),
            policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
          ),
          # External reconciliation against Stripe; reads are cached in recon.*,
          # so an hourly run costs few of the sandbox's Stripe reads.
          "stripe-match" => interval(Workflows::StripeMatch, stripe_match_every, id: "stripe-match")
        }.merge("card-payment-sweeper" => card_payment_sweeper, "refund-sweeper" => refund_sweeper, "billing" => billing)
      end

      # Counts finished days of usage and re-reads billing accounts that may
      # have missed a webhook (Billing::Sweep).
      def billing(every: Float(ENV.fetch("BILLING_SWEEP_EVERY_SECONDS", "3600")))
        interval(Billing::Sweep, every, id: "billing-sweep")
      end

      # Restarts refund workflows whose start was lost after core committed
      # the card refund (Workflows::RefundSweep).
      def refund_sweeper(every: Float(ENV.fetch("REFUND_SWEEP_EVERY_SECONDS", "300")))
        interval(Workflows::RefundSweep, every, id: "refund-sweep", args: [{ "min_age_seconds" => 300 }])
      end

      # Restarts or re-signals card payment workflows whose start or signal
      # was lost after core committed (Activities::SweepCardPayments).
      def card_payment_sweeper(every: Float(ENV.fetch("CARD_PAYMENT_SWEEP_EVERY_SECONDS", "300")))
        interval(Workflows::CardPaymentSweep, every, id: "card-payment-sweep", args: [{ "min_age_seconds" => 300 }])
      end

      # A schedule that starts the workflow every `every` seconds and skips a
      # run while the previous one is still going.
      def interval(workflow, every, id:, args: [])
        Schedule.new(
          action: Schedule::Action::StartWorkflow.new(workflow, *args, id:, task_queue: TASK_QUEUE),
          spec: Schedule::Spec.new(intervals: [Schedule::Spec::Interval.new(every:)]),
          policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
        )
      end

      def apply(client, schedules = definitions)
        schedules.each do |id, schedule|
          client.create_schedule(id, schedule)
          warn "created schedule #{id}"
        rescue Temporalio::Error::ScheduleAlreadyRunningError
          client.schedule_handle(id).update { Schedule::Update.new(schedule:) }
          warn "updated schedule #{id}"
        end
      end
    end
  end
end
