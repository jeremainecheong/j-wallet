# frozen_string_literal: true

module Risk
  # Answers Risk.check for many wallet payments at once. The scoring is the
  # same as for one (Signals, Judge); only the reading is done together, in
  # as many queries for a hundred payments as for one.
  class AssessMany
    OPERATION = "wallet_payment"

    # requests: [{actor:, key:, origin:, order_id:, from_wallet_id:}, ...]
    def initialize(requests)
      @requests = requests
    end

    # A check for each, in order.
    def call
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      checks = begin
        Assess.breaker.run { assess }
      rescue StandardError => e
        Risk.observer.failed(e) unless e.is_a?(Breaker::Open)
        @requests.map { fallback(it) }
      end
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      checks.each { report(it, seconds) }
      checks
    end

    private

    def assess
      store = StoreMany.new(Db.connection)
      known = store.about(@requests.map { |request| given(request).merge(request.slice(:order_id, :from_wallet_id)) })
      rules = CustomRules.current
      known.map do |fact, history|
        next Unchecked unless fact

        attempt = fact.attempt
        picture = fact.picture.with(rows: history)
        signals = Signals.from(attempt, picture)
        store.note_device(attempt, picture)
        Check.new(attempt, Judge.call(attempt, picture, signals, rules:), signals:)
      end
    end

    def given(request)
      api = request[:actor].start_with?("merchant:")
      origin = api ? NOWHERE : request[:origin]
      { id: Assess.check_id(request[:actor], OPERATION, request[:key]), operation: OPERATION, card_key: nil, at: Time.now,
        through_api: api, address_key: origin.address, device_key: origin.device }
    end

    def fallback(request)
      attempt = Attempt.build(**given(request), order_id: request[:order_id])
      Check.new(attempt, Fallback.call(attempt), degraded: true)
    end

    def report(check, seconds)
      return if check == Unchecked

      Risk.observer.checked(operation: OPERATION, action: check.verdict.action, degraded: check.degraded?, seconds:)
    end
  end
end
