# frozen_string_literal: true

require "json"

module Risk
  class Replay
    # Flink's part of a replay: the same patterns in plain Python, told about
    # each check as the changefeed would and asked at once what they found.
    class Watcher
      HOME = File.expand_path("../../../../../../../../python/fraud_watch/src", __dir__)
      LOOKED_FOR = %w[card_payment transfer].freeze # as in db/changefeeds/risk-checks.sql

      attr_reader :found

      def initialize(python: ENV.fetch("PYTHON", "python3"))
        @pipe = IO.popen([{ "PYTHONPATH" => HOME }, python, "-m", "fraud_watch.replay"], "r+")
        @holding = {}
        @found = []
      end

      # What a check of this attempt would be told.
      def about(attempt) = LOOKED_FOR.include?(attempt.operation) ? Findings.about(attempt, @holding) : {}

      def saw(attempt, verdict, signals, enforced:, outcome:)
        return unless LOOKED_FOR.include?(attempt.operation)

        row = attempt.kept.merge(action: verdict.action, enforced:, outcome:, signals:, created_at: attempt.at.utc.iso8601(6))
        @pipe.puts(JSON.generate(row))
        JSON.parse(@pipe.gets).each { hold(Findings::Found.parse(JSON.generate(it))) }
      end

      def close = @pipe.close

      private

      def hold(found)
        @holding[found.key] = { expires_at: found.expires_at, amount: found.evidence["amount"].to_i }
        @found << found
      end
    end
  end
end
