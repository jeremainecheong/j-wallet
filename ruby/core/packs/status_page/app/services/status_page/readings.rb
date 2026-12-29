# frozen_string_literal: true

module StatusPage
  # One reading per part of jwallet: its level, and what was wrong. Built from
  # three places: requests made to our own front doors, the money monitor's
  # views, and the alerts that are firing when an alert manager is running.
  #
  # Alerts that say our books may be wrong are left out on purpose. What to
  # tell the public about those is for a person to decide.
  class Readings
    Reading = Data.define(:level, :causes)

    ALL = COMPONENTS
    # A front door that does not answer: the parts behind it are down.
    DOORS = { "edge_api" => %w[payments wallets topups dashboard developers],
              "web" => %w[payments wallets topups dashboard] }.freeze
    # Where Stripe's news arrives. Payments still go through without it, late.
    SLOW_DOORS = { "stripe_bridge" => %w[payments topups] }.freeze

    # A few of anything can be stuck because of a customer's bank. More at
    # once is us, or Stripe.
    STUCK = 3
    # Each query gives a number, the parts it is about and from when it counts as trouble.
    CHECKS = {
      "card payments without an answer" => [%w[payments], STUCK, <<~SQL],
        SELECT count(*) FROM monitoring.payment_attempts WHERE kind = 'ORDER' AND status IN ('PENDING', 'UNKNOWN', 'CAPTURE_REQUESTED')
           AND updated_at BETWEEN now() - INTERVAL '1 day' AND now() - INTERVAL '10 minutes'
      SQL
      "top-ups without an answer" => [%w[topups], STUCK, <<~SQL],
        SELECT count(*) FROM monitoring.payment_attempts WHERE kind = 'TOPUP' AND status IN ('PENDING', 'UNKNOWN', 'CAPTURE_REQUESTED')
           AND updated_at BETWEEN now() - INTERVAL '1 day' AND now() - INTERVAL '10 minutes'
      SQL
      "payouts not sent" => [%w[payouts], STUCK, <<~SQL],
        SELECT count(*) FROM monitoring.payouts WHERE status = 'PENDING' AND updated_at < now() - INTERVAL '2 hours'
      SQL
      "minutes behind on news from Stripe" => [%w[payments topups], 15, <<~SQL],
        SELECT COALESCE(extract(epoch FROM now() - min(received_at)) / 60, 0)::INT8 FROM monitoring.stripe_events WHERE applied_at IS NULL
      SQL
      "minutes behind on webhooks" => [%w[developers], 5, <<~SQL],
        SELECT COALESCE(extract(epoch FROM now() - min(next_attempt_at)) / 60, 0)::INT8
          FROM monitoring.webhook_deliveries WHERE status = 'PENDING' AND next_attempt_at <= now()
      SQL
      "minutes behind on emails" => [%w[emails], 5, <<~SQL]
        SELECT COALESCE(extract(epoch FROM now() - min(next_attempt_at)) / 60, 0)::INT8
          FROM monitoring.emails WHERE status = 'PENDING' AND next_attempt_at <= now()
      SQL
    }.freeze

    # observability/prometheus/rules. Names not listed say nothing here.
    ALERTS = {
      "CockroachDown" => ["OUTAGE", ALL], "CockroachRangesUnavailable" => ["OUTAGE", ALL],
      "StripeUnavailable" => ["DEGRADED", %w[payments topups payouts]],
      "PaymentOutcomeUnknown" => ["DEGRADED", %w[payments]], "CardDeclineSpike" => ["DEGRADED", %w[payments topups]],
      "StripeEventsNotApplied" => ["DEGRADED", %w[payments topups]], "WebhookBacklog" => ["DEGRADED", %w[developers]],
      "EmailBacklog" => ["DEGRADED", %w[emails]], "ChangefeedBehind" => ["DEGRADED", %w[developers emails]],
      "DatabasePoolExhausted" => ["DEGRADED", %w[payments wallets]],
      "BudgetBurningFast" => ["DEGRADED", %w[payments wallets developers]]
    }.freeze
    # The same rule warns first and pages later; only the page is worth telling everyone.
    ONLY_PAGES = %w[PaymentOutcomeUnknown StripeEventsNotApplied].freeze
    SERVICES_DOWN = {
      "core" => ALL, "edge-api" => DOORS["edge_api"], "orchestrator" => %w[payments topups payouts],
      "stripe-bridge-worker" => %w[payments topups payouts], "webhook-dispatcher" => %w[developers],
      "webhook-delivery" => %w[developers], "mail-sender" => %w[emails], "mail-consumer" => %w[emails]
    }.freeze

    def initialize(db) = @db = db

    # {"payments" => Reading}, every part included.
    def call(probes:, alerts:)
      @found = COMPONENTS.to_h { [it, []] }
      doors(probes)
      books
      alerts.each { |alert| heed(**alert) }
      @found.transform_values do |found|
        Reading.new(level: found.map(&:first).max_by { LEVELS.index(it) } || "OPERATIONAL", causes: found.map(&:last).uniq)
      end
    end

    private

    def doors(probes)
      closed = probes.reject { |_, ok| ok }.keys
      closed.each do |name|
        trouble("OUTAGE", DOORS.fetch(name, []), "#{name} does not answer")
        trouble("DEGRADED", SLOW_DOORS.fetch(name, []), "#{name} does not answer")
      end
    end

    def books
      CHECKS.each do |what, (parts, limit, sql)|
        count = @db.get(Sequel.lit("(#{sql})")).to_i
        trouble("DEGRADED", parts, "#{count} #{what}") if count >= limit
      end
    end

    def heed(name:, severity: "", service: "")
      return if ONLY_PAGES.include?(name) && severity != "page"

      level, parts = name == "ServiceDown" ? ["OUTAGE", SERVICES_DOWN.fetch(service, [])] : ALERTS[name]
      trouble(level, parts, "alert #{name}") if parts
    end

    def trouble(level, parts, cause) = parts.each { @found.fetch(it) << [level, cause] }
  end
end
