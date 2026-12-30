# frozen_string_literal: true

require "temporalio/client"
require "temporalio/error"
require_relative "../orchestrator"
require_relative "workflows/ledger_integrity"
require_relative "funds"
require_relative "workflows/stripe_match"
require_relative "recovery"
require_relative "payouts/schedule_workflow"
require_relative "billing"
require_relative "bank_accounts"
require_relative "subscriptions"
require_relative "habits"
require_relative "invoices"
require_relative "reports"
require_relative "status_checks"
require_relative "personal_data"

module Jwallet
  module Orchestrator
    # Temporal schedules owned by the orchestrator. Applying them is
    # idempotent: a schedule that exists is updated to match.
    module Schedules
      Schedule = Temporalio::Client::Schedule

      # Replaced by recovery-sweep; deleted wherever an older release made them.
      RETIRED = %w[card-payment-sweeper refund-sweeper].freeze

      module_function

      def definitions(ledger_integrity_every: Float(ENV.fetch("LEDGER_INTEGRITY_EVERY_SECONDS", "3600")),
                      fund_releases_every: Float(ENV.fetch("FUND_RELEASES_EVERY_SECONDS", "3600")),
                      settle_delay_seconds: Integer(ENV.fetch("FUNDS_SETTLE_DELAY_SECONDS", "0")),
                      payouts_cron: ENV.fetch("PAYOUTS_CRON", "0 2 * * *"),
                      payout_minimum_minor: Integer(ENV.fetch("PAYOUT_MINIMUM_MINOR", "100")),
                      stripe_match_every: Float(ENV.fetch("STRIPE_MATCH_EVERY_SECONDS", "3600")),
                      recovery_every: Float(ENV.fetch("RECOVERY_SWEEP_EVERY_SECONDS", "300")),
                      billing_every: Float(ENV.fetch("BILLING_SWEEP_EVERY_SECONDS", "3600")),
                      bank_topups_every: Float(ENV.fetch("BANK_TOPUP_SWEEP_EVERY_SECONDS", "60")),
                      subscriptions_every: Float(ENV.fetch("SUBSCRIPTIONS_EVERY_SECONDS", "60")),
                      habits_every: Float(ENV.fetch("WALLET_HABITS_EVERY_SECONDS", "60")),
                      invoice_reminders_every: Float(ENV.fetch("INVOICE_REMINDERS_EVERY_SECONDS", "600")),
                      reports_every: Float(ENV.fetch("REPORTS_EVERY_SECONDS", "900")),
                      status_check_every: Float(ENV.fetch("STATUS_CHECK_EVERY_SECONDS", "60")),
                      personal_data_every: Float(ENV.fetch("PERSONAL_DATA_SWEEP_EVERY_SECONDS", "3600")))
        {
          # Never run two checks at once; a slow check makes the next one skip.
          "ledger-integrity" => interval(Workflows::LedgerIntegrity, ledger_integrity_every, id: "ledger-integrity"),
          # Works out every hash of the sealed log again from the ledger as it is now.
          "ledger-log" => interval(Workflows::LedgerIntegrity, 86_400, id: "ledger-log-check", args: ["ledger_log"]),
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
            spec: Schedule::Spec.new(cron_expressions: [payouts_cron]), policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
          ),
          # External reconciliation against Stripe; reads are cached in recon.*,
          # so an hourly run costs few of the sandbox's Stripe reads.
          "stripe-match" => interval(Workflows::StripeMatch, stripe_match_every, id: "stripe-match"),
          # Restarts whatever payment, refund, payout or dispute has lost its
          # workflow. Work younger than five minutes is still being started.
          "recovery-sweep" => interval(Recovery::SweepWorkflow, recovery_every, id: "recovery-sweep",
                                                                                args: [{ "min_age_seconds" => 300 }]),
          # Starts automatic top-ups for wallets that ran low, and collects what
          # wallets owe from money that has arrived.
          "bank-topups" => interval(Banks::Sweep, bank_topups_every, id: "bank-topup-sweep"),
          # Renews, retries, resumes and ends what shops' customers subscribed to.
          "subscriptions" => interval(Subscriptions::Sweep, subscriptions_every, id: "subscriptions-sweep"),
          # Sets the change from purchases aside once a wallet's day is up.
          "wallet-habits" => interval(Habits::Sweep, habits_every, id: "wallet-habits-sweep"),
          # Reminds shops' customers of invoices, at nine in the morning where the shop is.
          "invoice-reminders" => interval(Invoices::RemindersWorkflow, invoice_reminders_every, id: "invoice-reminders"),
          # Adds up the days that ended since, by each shop's own clock.
          "reports" => interval(Reports::Sweep, reports_every, id: "reports-sweep"),
          # Counts finished days of usage and re-reads billing accounts that may
          # have missed a webhook.
          "billing" => interval(Billing::Sweep, billing_every, id: "billing-sweep"),
          # What the public status page shows.
          "status-check" => interval(StatusChecks::CheckWorkflow, status_check_every, id: "status-check"),
          # Deletes accounts whose time has come, and data that is too old.
          "personal-data" => interval(PersonalData::SweepWorkflow, personal_data_every, id: "personal-data-sweep")
        }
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
        retire(client)
      end

      def retire(client, ids = RETIRED)
        ids.each do |id|
          client.schedule_handle(id).delete
          warn "deleted schedule #{id}"
        rescue Temporalio::Error::RPCError => e
          raise unless e.code == Temporalio::Error::RPCError::Code::NOT_FOUND
        end
      end
    end
  end
end
