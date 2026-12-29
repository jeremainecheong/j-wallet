# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    # Asks the reconciliation service to check the finished world, after
    # planting a few honest mistakes on the Stripe side for it to find, so the
    # operations console has real exceptions to work through.
    class Books
      RUNS = Sequel[:recon][:runs]
      EXCEPTIONS = Sequel[:recon][:exceptions]
      DAY = 86_400
      # What went wrong on the Stripe side: days ago, amount, type and text.
      STRAY_TXNS = [[11, 4200, "adjustment", "Manual adjustment by support"], [6, -1875, "adjustment", "Network fee correction"],
                    [2, 4200, "adjustment", "Credit without a reference"]].freeze
      # People's work on what recon found, oldest exception first.
      CASEWORK = [["Tomas Ekwall", "Asked Stripe support for the reason. Waiting for their reply."],
                  ["Nadia Brook", "Looks like a scheme fee. Checking against the monthly statement."]].freeze

      def initialize(admin:, stripe:, ends_at:, log: ->(message) { warn message })
        @admin = admin
        @stripe = stripe
        @ends_at = ends_at.to_i
        @log = log
      end

      # Returns {"ledger_integrity" => findings, "stripe_match" => findings}, or nil when recon is not running.
      def check(days:, timeout: 120)
        plant
        tries = 0
        begin
          compare(days, timeout)
        rescue Interrupted
          (tries += 1) < 3 ? retry : raise
        end
      end

      private

      # The database asked a check to start over because the world was still being written.
      class Interrupted < StandardError; end

      def compare(days, timeout)
        checks = { "ledger_integrity" => {}, "stripe_match" => { window_start: Time.at(@ends_at - ((days + 2) * DAY)) } }
        runs = checks.map { |type, window| enqueue(type, **window) }
        return unless wait_for(runs, timeout)

        age_exceptions
        checks.keys.zip(runs).to_h { |type, id| [type, findings(id)] }
      end

      def plant
        STRAY_TXNS.each do |days_ago, amount, type, description|
          Timeline.at(Time.at(@ends_at - (days_ago * DAY))) do
            @stripe.control("balance_transactions", { type:, amount:, currency: "usd", description: })
          end
        end
      end

      def enqueue(run_type, **window)
        @admin[RUNS].returning(:id).insert(run_type:, idempotency_key: "demo:#{run_type}:#{SecureRandom.uuid}",
                                           **window).first[:id]
      end

      def wait_for(runs, timeout)
        deadline = Time.now + timeout
        until @admin[RUNS].where(id: runs).exclude(status: %w[DONE FAILED]).empty?
          return @log.call("demo: reconciliation has not answered yet; its next run fills the console") if Time.now > deadline

          sleep 0.5
        end
        true
      end

      def findings(run_id)
        run = @admin[RUNS].where(id: run_id).first
        return @admin[EXCEPTIONS].where(run_id:).count if run[:status] == "DONE"

        raise run[:error].to_s.include?("SerializationFailure") ? Interrupted : RuntimeError,
              "#{run[:run_type]} failed: #{run[:error]}"
      end

      # Each exception opened the morning after its transaction, and someone has started on the oldest.
      def age_exceptions
        mirror = Sequel[:recon][:stripe_balance_txns]
        open = @admin[EXCEPTIONS].where(resolved_at: nil).exclude(stripe_id: nil).all.filter_map do |row|
          created = @admin[mirror].where(stripe_txn_id: row[:stripe_id]).get(:created)
          [row[:id], created] if created
        end
        open.sort_by(&:last).each_with_index do |(id, created), i|
          owner, note = CASEWORK[i]
          handled = owner ? { owner:, note: } : {}
          @admin[EXCEPTIONS].where(id:).update(opened_at: created + (DAY / 2), **handled)
        end
      end
    end
  end
end
