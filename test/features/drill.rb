#!/usr/bin/env ruby
# frozen_string_literal: true

# How fast a switch works, measured from outside over gRPC. See README.md for how to run it.
#
#   ruby drill.rb stop      two cores make invoices without a pause; the feature is stopped at one of them, again and again
#   ruby drill.rb heal      a core whose shared payments are broken (broken_core.rb), and many buyers who try to pay there
#   ruby drill.rb cost      what asking about a feature costs, inside one process
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core"
require "jwallet/core_stub"
require "jwallet_proto"
require "json"
require "securerandom"

V1 = Jwallet::Core::V1
DB = Jwallet::Core.db

module Drill
  module_function

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  def once = V1::IdempotencyContext.new(actor: "drill", key: SecureRandom.uuid)
  def usd(amount_minor) = V1::Money.new(amount_minor:, currency: "USD")
  def core(port, service) = V1.const_get(service)::Stub.new("127.0.0.1:#{port}", :this_channel_is_insecure, interceptors: [token])
  def token = Jwallet::CoreStub::CallerToken.new(ENV.fetch("CORE_TOKEN_EDGE_API"))

  # In milliseconds, rounded.
  def spread(seconds)
    sorted = seconds.sort.map { (it * 1000).round }
    { count: sorted.size, median: sorted[sorted.size / 2], slowest: sorted.last }
  end

  def staff
    @staff ||= begin
      email = "drill-#{SecureRandom.hex(4)}@example.com"
      id = Operators.create(DB, email:, name: "Drill", role: "OPERATOR", actor: "drill").fetch("operator_id")
      V1::StaffContext.new(session_token: Operators.open_session(DB, operator_id: id, via: "drill").fetch("token"))
    end
  end

  def change(port, key, action) = core(port, :FeaturesService).change_feature(V1::ChangeFeatureRequest.new(staff:, key:, action:))

  def shop
    id = core(50_051, :MerchantsService)
         .create_merchant(V1::CreateMerchantRequest.new(idempotency: once, name: "Drill Shop", fee_bps: 290)).merchant_id
    core(50_051, :OnboardingService).verify_for_test(V1::VerifyForTestRequest.new(idempotency: once, merchant_id: id))
    id
  end

  # ---- stop -----------------------------------------------------------------

  def stop(rounds: 20, clients: 4)
    merchant_id = shop
    made = { 50_051 => [], 50_052 => [] }
    running = true
    threads = made.keys.flat_map { |port| Array.new(clients) { Thread.new { invoices(port, merchant_id, made[port]) while running } } }
    lags = Array.new(rounds) { one_stop(made) }
    running = false
    threads.each(&:join)
    puts JSON.pretty_generate(
      last_new_invoice_after_the_answer_ms: { same_core: spread(lags.map(&:first)), other_core: spread(lags.map(&:last)) },
      invoices_made: made.values.sum(&:size), clients: clients * 2
    )
  ensure
    change(50_051, "invoices", "START")
  end

  # How long after the stop was answered a core still began something new.
  def one_stop(made)
    change(50_051, "invoices", "START")
    sleep(0.8 + rand(0.5))
    change(50_051, "invoices", "STOP")
    answered = now
    sleep(1.2)
    made.values.map { |begun| [(begun.max || answered) - answered, 0].max }
  end

  # Notes when each one that went through was begun.
  def invoices(port, merchant_id, begun)
    draft = V1::InvoiceDraft.new(customer_name: "Ada", due_on: (Date.today + 7).iso8601,
                                 lines: [V1::InvoiceLine.new(name: "Work", quantity: "1", price_minor: 1_000)])
    started = now
    core_of(port).create_invoice(V1::CreateInvoiceRequest.new(idempotency: once, merchant_id:, kind: :INVOICE_KIND_INVOICE, draft:))
    begun << started
  rescue GRPC::FailedPrecondition => e
    raise unless e.metadata["error-code"] == "feature_off"

    sleep(0.005)
  end

  def core_of(port) = (Thread.current[:cores] ||= {})[port] ||= core(port, :InvoicesService)

  # ---- heal -----------------------------------------------------------------

  def heal(buyers: 200, at_once: 16, port: 50_054)
    change(50_051, "shared_payments", "START")
    sleep(1)
    merchant_id = shop
    work = Queue.new
    Array.new(buyers) { work << purchase(merchant_id) }
    work.close
    began = now
    results = Array.new(at_once) { Thread.new { (work.size + 1).times.filter_map { work.pop&.then { |p| pay(port, *p, began) } } } }
                   .flat_map(&:value)
    paid = DB[Payments::TABLE].where(order_id: results.map { it[:order_id] }).group_and_count(:order_id).map(:count)
    puts JSON.pretty_generate(
      buyers:, at_once:, paid: paid.size, paid_twice: paid.count { it > 1 },
      buyers_who_saw_an_error: results.count { it[:errors].positive? }, errors: results.sum { it[:errors] },
      last_error_after_ms: ((results.filter_map { it[:last_error] }.max || 0) * 1000).round,
      switch: Features.desk(DB).page("shared_payments").then { { stopped: it.entry.switch.stopped, why: it.changes.first.note } }
    )
  ensure
    change(50_051, "shared_payments", "START")
  end

  def purchase(merchant_id)
    wallet_id = core(50_051, :WalletService).open_wallet(V1::OpenWalletRequest.new(owner_id: SecureRandom.uuid, currency: "USD")).wallet_id
    Wallet.fund_for_test(DB, actor: "drill", key: SecureRandom.uuid, wallet_id:,
                             amount: Jwallet::Shared::Money.new(amount_minor: 5_000, currency: "USD"))
    order = core(50_051, :OrdersService).create_order(
      V1::CreateOrderRequest.new(idempotency: once, merchant_id:, intent: :ORDER_INTENT_CAPTURE, amount: usd(1_000))
    ).order
    [order.id, wallet_id]
  end

  # As the app does it: the same request, with the same key, until there is an answer.
  def pay(port, order_id, wallet_id, began)
    request = V1::PayWithWalletRequest.new(idempotency: once, order_id:, wallet_id:)
    orders = Thread.current[:orders] ||= core(port, :OrdersService)
    seen = { order_id:, errors: 0, last_error: nil }
    begin
      orders.pay_with_wallet(request)
      seen
    rescue GRPC::Unknown
      seen[:errors] += 1
      seen[:last_error] = now - began
      raise "still broken after 50 tries" if seen[:errors] > 50

      sleep(0.1)
      retry
    end
  end

  # ---- cost -----------------------------------------------------------------

  def cost(times: 500_000)
    Features::Live.watch!
    id = SecureRandom.uuid
    [["on for everyone", nil], ["for 50% of shops", 50]].each do |words, percentage|
      change(50_051, "deals", "START")
      share(percentage || 100)
      sleep(1)
      micros = Array.new(5) do
        started = now
        times.times { Features.on?("deals", id) }
        (now - started) / times * 1_000_000
      end.min
      puts format("%-18<words>s %<micros>.2f microseconds to ask", words:, micros:)
    end
  ensure
    share(100)
  end

  def share(percentage)
    core(50_051, :FeaturesService).change_feature(V1::ChangeFeatureRequest.new(staff:, key: "deals", action: "PERCENTAGE", percentage:))
  end
end

Drill.public_send(%w[stop heal cost].find { it == ARGV.first } || abort("ruby drill.rb stop|heal|cost"))
