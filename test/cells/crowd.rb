# frozen_string_literal: true

require "grpc"
require "securerandom"
require "jwallet/core_stub"
require "jwallet/core/v1/orders_services_pb"
require "jwallet/core/v1/refunds_services_pb"

# People who buy things. They arrive when they arrive, whether or not anybody
# before them was served, and everything they were told is written down.
#
# All their requests pass through one caller with a limited number of threads,
# as they would through edge_api. So if a broken cell could hold those threads,
# everybody would feel it here too.
class Crowd
  V1 = Jwallet::Core::V1
  AGAIN = [GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, GRPC::Cancelled, GRPC::Unknown, GRPC::ResourceExhausted].freeze
  THREADS = Integer(ENV.fetch("CALLER_THREADS", "48"))
  DEADLINE = 8 # seconds, as edge_api has it
  GIVES_UP = 150

  Shop = Struct.new(:id, :cell, :rate)
  # at: when they wanted to pay. seconds: until they knew. first: what the first try said, nil when it worked.
  Visit = Struct.new(:shop, :wallet_cell, :at, :seconds, :first, :answer)
  Sale = Struct.new(:order, :payment, :shop, :wallet, :amount, :fee, :refunded)

  attr_reader :visits, :sales, :wrong

  # wallets: {cell => [id]}. local: how many of a hundred customers shop in the cell of their wallet.
  def initialize(shops, wallets, local: 80)
    @orders, @refunds = [V1::OrdersService, V1::RefundsService].map { Jwallet::CoreStub.build(it, nil, caller: "edge_api") }
    @shops, @wallets, @local = shops, wallets, local
    @visits, @sales, @wrong = Array.new(3) { Queue.new }
    @slots = SizedQueue.new(THREADS)
    @people = Queue.new
    @clock = Thread.new { arrive }
  end

  # Nobody new comes. Those who are here get their answers.
  def stop
    @closing = true
    @clock.join
    @people.pop.join until @people.empty?
  end

  private

  def arrive
    random = Random.new(1)
    due = now
    until @closing
      total = @shops.sum(&:rate)
      due += -Math.log(1 - random.rand) / total
      sleep([due - now, 0].max)
      point = random.rand * total
      shop = @shops.find { (point -= it.rate).negative? } || @shops.last
      @people << Thread.new { visit(shop) }
    end
  rescue StandardError => e
    @wrong << "no more customers: #{e.class}: #{e.message}"
  end

  def visit(shop)
    cell = rand(100) < @local ? shop.cell : (@wallets.keys - [shop.cell]).sample
    seen = Visit.new(shop, cell, Time.now, nil, nil, nil)
    started = now
    amount = rand(100..5_000)
    order = place(seen, shop, amount)
    pay(seen, shop, order, @wallets.fetch(cell).sample, amount) if order
    seen.seconds = now - started
    seen.answer ||= "ok"
    @visits << seen
  rescue StandardError => e
    @wrong << "a customer crashed: #{e.class}: #{e.message[0, 200]}"
  end

  def place(seen, shop, amount)
    request = V1::CreateOrderRequest.new(idempotency: idempotency("merchant:#{shop.id}"), merchant_id: shop.id,
                                         intent: :ORDER_INTENT_CAPTURE, amount: usd(amount))
    call(seen) { |deadline| @orders.create_order(request, deadline:) }&.order&.id
  end

  def pay(seen, shop, order, wallet, amount)
    request = V1::PayWithWalletRequest.new(idempotency: idempotency("buyer"), order_id: order, wallet_id: wallet, expected_minor: amount)
    paid = call(seen) { |deadline| @orders.pay_with_wallet(request, deadline:) } or return
    sale = Sale.new(order, paid.payment_id, shop, wallet, amount, paid.fee.amount_minor, 0)
    @sales << sale
    refund(sale) if rand(100) < 6
  end

  def refund(sale)
    part = rand(1..sale.amount)
    request = V1::CreateRefundRequest.new(idempotency: idempotency("merchant:#{sale.shop.id}"), order_id: sale.order,
                                          amount: usd(part), reason: "drill")
    about = Visit.new(sale.shop, nil, Time.now, nil, nil, nil)
    call(about) { |deadline| @refunds.create_refund(request, deadline:) } ? sale.refunded = part : @wrong << "refund: #{about.answer}"
  end

  # Repeats a request with its key for as long as nobody can say what came of it.
  def call(seen)
    started = now
    begin
      @slots << true
      begin
        yield(Time.now + DEADLINE)
      ensure
        @slots.pop
      end
    rescue *AGAIN => e
      seen.first ||= "#{e.class.name.split('::').last}: #{e.details}"[0, 80]
      if now - started < GIVES_UP
        sleep(0.3 + (rand * 0.4))
        retry
      end
      seen.answer = "gave up"
      nil
    rescue GRPC::BadStatus => e
      seen.answer = "#{e.class}: #{e.details}".gsub(/\h{8}-[\h-]+/, "...")
      nil
    end
  end

  def idempotency(actor) = V1::IdempotencyContext.new(actor:, key: SecureRandom.uuid)
  def usd(amount) = V1::Money.new(amount_minor: amount, currency: "USD")
  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
