# frozen_string_literal: true

require "digest"

module Risk
  # Answers one Risk.check: reads the facts, scores them, and falls back to
  # simple limits when that fails for any reason at all. A mistake in here may
  # let something doubtful through; it must never stop a shop from selling.
  class Assess
    BREAKER = Breaker.new

    class << self
      attr_writer :breaker

      def breaker = @breaker || BREAKER

      # The same request always gets the same id, so a repeat is one check.
      def check_id(*parts)
        hex = Digest::SHA256.hexdigest(JSON.generate(parts))
        "#{hex[0, 8]}-#{hex[8, 4]}-8#{hex[13, 3]}-a#{hex[17, 3]}-#{hex[20, 12]}"
      end
    end

    def initialize(operation:, actor:, key:, amount: nil, card: nil, store: nil, **ids)
      @operation = operation
      @api = actor.start_with?("merchant:")
      origin = @api ? NOWHERE : Risk.origin
      @given = { id: check_id(actor, operation, key), operation:, card_key: card, at: Time.now, through_api: @api,
                 address_key: origin.address, device_key: origin.device }
      if amount
        @given[:amount] = amount.amount_minor
        @given[:currency] = amount.currency
      end
      @ids = ids
      @store = store
    end

    def call
      started = clock
      check = begin
        self.class.breaker.run { assess }
      rescue StandardError => e
        Risk.observer.failed(e) unless e.is_a?(Breaker::Open)
        attempt = Attempt.build(**@given, **@ids.slice(:order_id, :buyer_id, :merchant_id))
        Check.new(attempt, Fallback.call(attempt), degraded: true)
      end
      report(check, clock - started)
      check
    end

    private

    def assess
      store = @store || Store.new(Db.connection)
      facts = store.facts(@given, @ids) or return Unchecked
      attempt = facts.attempt
      picture = facts.picture.with(rows: store.history(attempt), live: live(attempt))
      signals = Signals.from(attempt, picture)
      store.note_device(attempt, picture)
      Check.new(attempt, Judge.call(attempt, picture, signals, rules: CustomRules.current), signals:)
    end

    # No pattern says anything about paying from a balance or a shop's payout.
    def live(attempt) = %w[card_payment transfer].include?(attempt.operation) ? Findings.about(attempt) : {}

    def report(check, seconds)
      return if check == Unchecked

      Risk.observer.checked(operation: @operation, action: check.verdict.action, degraded: check.degraded?, seconds:)
    end

    def check_id(...) = self.class.check_id(...)

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
