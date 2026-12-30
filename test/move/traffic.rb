# frozen_string_literal: true

require "grpc"
require "jwallet/core/v1/orders_services_pb"
require "jwallet/core/v1/refunds_services_pb"

# Customers. They arrive when they arrive (an open loop), whether or not the
# ones before them were served, and everything they were told is written down.
class Traffic
  V1 = Jwallet::Core::V1
  AGAIN = [GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, GRPC::Cancelled, GRPC::Unknown].freeze
  PATIENCE = 25 # seconds until an answer comes too late, which is a failure
  # It is still asked for until then: only an answer says whether money moved.
  GIVES_UP = 120

  Call = Data.define(:kind, :shop, :at, :seconds, :repeats, :answer)
  Sale = Struct.new(:order, :payment, :shop, :wallet, :amount, :fee, :refunded)

  attr_reader :calls, :sales, :wrong

  # shops: {merchant id => arrivals a second}
  def initialize(ports, token:, shops:, wallets:, poor:, workers: 96)
    metadata = Class.new(GRPC::ClientInterceptor) do
      define_method(:request_response) do |metadata: nil, **, &call|
        metadata["authorization"] = "Bearer #{token}"
        call.call
      end
    end
    @orders, @refunds = [V1::OrdersService, V1::RefundsService].map do |service|
      ports.map { service::Stub.new("127.0.0.1:#{it}", :this_channel_is_insecure, interceptors: [metadata.new]) }
    end
    @shops, @wallets, @poor = shops, wallets, poor
    @calls, @sales, @wrong = Array.new(3) { Queue.new }
    @arrivals = Queue.new
    @workers = Array.new(workers) { Thread.new { serve } }
    @clock = Thread.new { arrive }
  end

  def stop
    @closing = true
    @clock.join
    @arrivals.close
    @workers.each(&:join)
  end

  private

  def arrive
    random = Random.new(1)
    due = @shops.transform_values { now }
    until @closing
      shop, at = due.min_by(&:last)
      sleep([at - now, 0].max)
      @arrivals << shop
      due[shop] = at + (-Math.log(1 - random.rand) / @shops[shop]) # Poisson
    end
  end

  def serve
    while (shop = @arrivals.pop) do visit(shop, rand(100)) end
  rescue StandardError => e
    @wrong << "a customer crashed: #{e.class}: #{e.message}"
  end

  def visit(shop, luck)
    amount = rand(100..5_000)
    key = SecureRandom.uuid
    order = place(shop, amount, key) or return
    return turned_away(shop, order) if luck < 3

    wallet = @wallets.sample
    request = V1::PayWithWalletRequest.new(idempotency: idempotency("buyer", SecureRandom.uuid), order_id: order,
                                           wallet_id: wallet, expected_minor: amount)
    copies = luck < 8 ? 2 : 1 # a double tap
    paid = Array.new(copies) { Thread.new { call(:pay, shop) { |n, d| @orders[n].pay_with_wallet(request, deadline: d) } } }.map(&:value)
    return if paid.include?(nil)
    return @wrong << "one key paid twice: #{paid.map(&:payment_id)}" if paid.map(&:payment_id).uniq.size > 1

    sale = Sale.new(order, paid.first.payment_id, shop, wallet, amount, paid.first.fee.amount_minor, 0)
    @sales << sale
    @wrong << "one key made two orders" if luck.between?(8, 10) && place(shop, amount, key) != order
    refund(sale) if luck >= 88
  end

  def place(shop, amount, key)
    request = V1::CreateOrderRequest.new(idempotency: idempotency("merchant:#{shop}", key), merchant_id: shop,
                                         intent: :ORDER_INTENT_CAPTURE, amount: usd(amount))
    call(:order, shop) { |n, d| @orders[n].create_order(request, deadline: d) }&.order&.id
  end

  def turned_away(shop, order)
    request = V1::PayWithWalletRequest.new(idempotency: idempotency("buyer", SecureRandom.uuid), order_id: order, wallet_id: @poor)
    call(:pay_poor, shop, expected: GRPC::FailedPrecondition) { |n, d| @orders[n].pay_with_wallet(request, deadline: d) }
      .then { @wrong << "an empty wallet paid" if it }
  end

  def refund(sale)
    part = rand(1..sale.amount)
    request = V1::CreateRefundRequest.new(idempotency: idempotency("merchant:#{sale.shop}", SecureRandom.uuid),
                                          order_id: sale.order, amount: usd(part), reason: "drill")
    sale.refunded = part if call(:refund, sale.shop) { |n, d| @refunds[n].create_refund(request, deadline: d) }
  end

  # Repeats a request, with its key, only when nobody can say what came of it.
  # Any other error is an answer, and only the expected one is right.
  def call(kind, shop, expected: nil)
    started, clock, repeats, port = Time.now, now, [], rand(@orders.size)
    begin
      answer = yield((port + repeats.size) % @orders.size, Time.now + 9)
      kept(kind, shop, started, clock, repeats, now - clock > PATIENCE ? "answered too late: #{kind}" : "ok")
      answer
    rescue *AGAIN => e
      repeats << "#{e.class.name.split('::').last}: #{e.details}"
      if now - clock < GIVES_UP
        sleep(0.05)
        retry
      end
      kept(kind, shop, started, clock, repeats, "gave up: #{e.class}")
      nil
    rescue GRPC::BadStatus => e
      kept(kind, shop, started, clock, repeats, expected && e.is_a?(expected) ? "ok" : "#{kind}: #{e.class}: #{e.details}".gsub(/\h{8}-[\h-]+/, "..."))
      nil
    end
  end

  def kept(kind, shop, at, clock, repeats, answer) = @calls << Call.new(kind:, shop:, at:, seconds: now - clock, repeats:, answer:)
  def idempotency(actor, key) = V1::IdempotencyContext.new(actor:, key:)
  def usd(amount) = V1::Money.new(amount_minor: amount, currency: "USD")
  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
