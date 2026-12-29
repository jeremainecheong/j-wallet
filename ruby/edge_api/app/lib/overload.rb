# frozen_string_literal: true

require "json"
require "jwallet/telemetry"

# Rack middleware that turns requests away while too many are waiting for a
# thread. Without it a burst beyond what the server can do makes everybody wait,
# then wait longer: at twice our capacity the queue reached 20 seconds, and went
# on making new arrivals wait after the burst had ended. With it the wait stays
# near a second, and the rest are told at once to try again.
#
# What goes first is what can wait best. Someone looking at their history can
# look again in a moment; someone at a till with a queue behind them cannot. So
# each kind of request has its own limit, and as the queue grows, looking stops
# before opening a checkout does, and that stops before paying does.
#
# Puma hands out the oldest request first, so the ones turned away are those
# that have already waited longest. Nothing has happened to them yet, so
# repeating them is safe: a 503 with Retry-After always means that here.
class Overload
  MESSAGE = "jwallet is busy right now. Nothing has happened yet; try again in a moment."
  # Health checks: a busy server is not a broken one, and must not be restarted.
  ALWAYS_SERVED = "/up"

  # Requests queued behind the one this thread is serving. Nil outside Puma.
  QUEUE = -> { Thread.current.puma_server&.backlog if Thread.current.respond_to?(:puma_server) }

  # The share of max_waiting that may be queued before a kind is turned away,
  # and the most seconds it is asked to stay away. People looking are spread
  # over a few seconds, or they would all be back at once.
  LIMITS = { look: 0.35, checkout: 0.7, act: 1.0 }.freeze
  RETRY_AFTER = { look: 1..4, checkout: 1..2, act: 1..1 }.freeze

  # Enough of a GraphQL body to see what it asks for; our clients send the query first.
  PEEK = 256
  MUTATION = /"query"\s*:\s*"(?:\\n|\s)*mutation\b/
  # What stands between a buyer and paying, by the names web/graphql gives them.
  CHECKOUT_QUERY = /"query"\s*:\s*"(?:\\n|\s)*query\ (?:Checkout|OrderPreview|PaymentAttempt|PaymentLink|GuestPayment|LinkBuyer|
                                                       LinkReward|SubscriptionOffer|TillSale|TillBuyer|MoneyRequest)\b/x
  # The same for a shop: is this order, sale or card payment through yet?
  CHECKOUT_PATH = %r{\A/(?:v1/orders|till/sales)/[^/]+(?:/card_payment)?\z}

  TURNED_AWAY = Jwallet::Telemetry::Metrics::TURNED_AWAY

  def initialize(app, max_waiting:, waiting: QUEUE)
    @app = app
    @limits = LIMITS.transform_values { (max_waiting * it).floor }
    @waiting = waiting
  end

  def call(env)
    queued = @waiting.call.to_i
    return @app.call(env) if queued <= @limits[:look] || env["PATH_INFO"] == ALWAYS_SERVED

    kind = kind_of(env)
    return @app.call(env) if queued <= @limits[kind]

    TURNED_AWAY.increment(labels: { kind: })
    body = graphql?(env) ? graphql_error : rest_error
    headers = { "content-type" => "application/json; charset=utf-8", "retry-after" => rand(RETRY_AFTER[kind]).to_s }
    [503, headers, [JSON.generate(body)]]
  end

  private

  def kind_of(env)
    return graphql_kind(env) if graphql?(env)
    return :look if env["PATH_INFO"].start_with?("/ops/") # staff read here, by POST
    return :act unless %w[GET HEAD].include?(env["REQUEST_METHOD"])

    CHECKOUT_PATH.match?(env["PATH_INFO"]) ? :checkout : :look
  end

  def graphql?(env) = env["PATH_INFO"] == "/graphql"

  def graphql_kind(env)
    input = env["rack.input"] or return :look
    start = input.read(PEEK).to_s.b
    input.rewind
    if MUTATION.match?(start) then :act
    elsif CHECKOUT_QUERY.match?(start) then :checkout
    else :look
    end
  end

  def rest_error
    ErrorEnvelope.body(type: "api_error", code: "service_unavailable", message: MESSAGE, request_id: nil)
  end

  def graphql_error
    { errors: [{ message: MESSAGE, extensions: { code: "RETRY" } }] }
  end
end
