# frozen_string_literal: true

require "securerandom"

module Risk
  # Puts the past through today's rules, exactly as it was at each moment, and
  # counts the honest customers they would have stopped. Then lets thieves
  # loose on the same shops. Reads only, unless asked to keep what it found.
  class Replay
    # One thing somebody did, and what the rules make of it.
    Scored = Data.define(:event, :attempt, :verdict, :signals) do
      # Nobody has said since that it was not them.
      def honest? = event.disputed_at.nil?
      def stopped? = verdict.action != "ALLOW"
      # A held payment goes through for the customer; anything else is stopped in front of them.
      def felt? = stopped? && !(attempt.payment? && verdict.action == "HOLD")
    end

    Report = Data.define(:scored, :attacks)

    # places: invent browsers and addresses for a history that has none.
    def initialize(db, places: false)
      @history = History.new(db)
      @places = places
    end

    # attacks: false leaves the made-up thieves out.
    def call(attacks: true)
      events = @history.events
      memory = Memory.new(buyers: @history.buyers, shops: @history.shops)
      scored = score(events, memory)
      Report.new(scored:, attacks: attacks ? Attacks.new(memory, events).call : [])
    end

    # Keeps the checks as if they had been made at the time, for a history that
    # has none. They stopped nothing.
    def self.keep(db, scored)
      scored.each_slice(500) { |slice| Writer.save(*slice.map { row(it) }, db:) }
    end

    def self.row(scored)
      event = scored.event
      answer = scored.verdict.to_h.slice(:action, :score, :reasons)
      became = { reference_id: event.reference_id, outcome: scored.honest? ? event.outcome : "DISPUTED" }
      { **scored.attempt.kept, **answer, **became, signals: scored.signals, enforced: false, degraded: false }
    end
    private_class_method :row

    private

    def score(events, memory)
      places = Places.new(events) if @places
      events.map do |event|
        attempt = Attempt.build(id: SecureRandom.uuid, **event.row, **places&.of(event).to_h)
        verdict, signals = memory.check(attempt, outcome: event.outcome, disputed_at: event.disputed_at)
        Scored.new(event:, attempt:, verdict:, signals:)
      end
    end
  end
end
