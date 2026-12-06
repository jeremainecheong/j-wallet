# frozen_string_literal: true

require "temporalio/client"
require "temporalio/error"
require_relative "../orchestrator"
require_relative "workflows/ledger_integrity"
require_relative "funds"
require_relative "workflows/stripe_match"
require_relative "payouts/schedule_workflow"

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
          "ledger-integrity" => Schedule.new(
            action: Schedule::Action::StartWorkflow.new(Workflows::LedgerIntegrity, id: "ledger-integrity",
                                                                                    task_queue: TASK_QUEUE),
            spec: Schedule::Spec.new(intervals: [Schedule::Spec::Interval.new(every: ledger_integrity_every)]),
            # Never run two checks at once; a slow check makes the next one skip.
            policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
          ),
          # Moves settled pending funds to available and releases due
          # reserves, ahead of the daily payout run.
          "fund-releases" => Schedule.new(
            action: Schedule::Action::StartWorkflow.new(Funds::ReleaseWorkflow,
                                                        { "currency" => "USD", "settle_delay_seconds" => settle_delay_seconds },
                                                        id: "fund-releases", task_queue: TASK_QUEUE),
            spec: Schedule::Spec.new(intervals: [Schedule::Spec::Interval.new(every: fund_releases_every)]),
            policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
          ),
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
          "stripe-match" => Schedule.new(
            action: Schedule::Action::StartWorkflow.new(Workflows::StripeMatch, id: "stripe-match",
                                                                                task_queue: TASK_QUEUE),
            spec: Schedule::Spec.new(intervals: [Schedule::Spec::Interval.new(every: stripe_match_every)]),
            policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
          )
        }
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
