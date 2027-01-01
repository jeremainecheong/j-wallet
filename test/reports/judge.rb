# frozen_string_literal: true

# Customers pay and shops refund while others read the shops' reports, and every
# report is held against what was known when it was asked for: it must have every
# sale that was confirmed before, and none that began after. In the end nothing may
# differ by a cent. test/reports/drill.sh breaks things meanwhile.
#
#   ruby judge.rb SECONDS
#
#   PATIENCE   how long a client asks again before it gives up, in seconds (10)

$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core"
require "securerandom"

SECONDS = Float(ARGV.fetch(0, "60"))
SHOPS = 4
PAYERS = 4
READERS = 3

db = Jwallet::Core.db
now = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
key = -> { SecureRandom.uuid }
usd = ->(amount) { Jwallet::Shared::Money.new(amount_minor: amount, currency: "USD") }

shops = Array.new(SHOPS) do
  id = Merchants.create(db, actor: "drill", key: key.call, name: "Drill Shop", fee_bps: 290).fetch("merchant_id")
  Onboarding.verify_for_test(db, actor: "drill", key: key.call, merchant_id: id)
  { id:, lock: Mutex.new, asked: Hash.new(0), sure: Hash.new(0) }
end
wallets = Array.new(PAYERS) do
  owner = SecureRandom.uuid
  Identity.verify_for_test(db, actor: "drill", key: key.call, buyer_id: owner)
  Wallet.open(db, owner_id: owner, currency: "USD")
end

# What a client does when the server was busy or gone: the same request again, with the same key.
again = lambda do |&block|
  until_when = now.call + Float(ENV.fetch("PATIENCE", "10"))
  begin
    block.call
  rescue Jwallet::Shared::Db::RetriesExhausted, Sequel::DatabaseError
    raise if now.call > until_when

    sleep 0.2
    retry
  end
end

# Adds to what may be in a report before the money moves, and to what must be in it afterwards.
move = lambda do |shop, change, &block|
  shop[:lock].synchronize { change.each { |name, by| shop[:asked][name] += by } }
  again.call(&block)
  shop[:lock].synchronize { change.each { |name, by| shop[:sure][name] += by } }
end
seen = ->(shop, name) { shop[:lock].synchronize { shop[name].dup } }

heard = Queue.new
Reports::Analytics.observer = Object.new.tap { |ear| ear.define_singleton_method(:answered) { |*said| heard << (Thread.current[:heard] = said.compact.join(" ")) } }
Reports::Analytics.use_clickhouse
problems = Queue.new
times = Queue.new

whole = lambda do |shop|
  today = Reports.calendar(db, shop[:id])[:today]
  Reports.statement(db, merchant_id: shop[:id], from: today - 1, to: today)
end

# Until ClickHouse answers for the shop, or false after 90 seconds. Yields what it said.
from_clickhouse = lambda do |shop, &block|
  Reports::Analytics.instance_variable_set(:@rests_until, 0.0)
  patience = now.call + 90
  loop do
    heard.clear
    copy = again.call { whole.call(shop) }
    break block.call(copy) || true if heard.pop == "clickhouse"
    break false if now.call > patience

    sleep 0.5
  end
end

# A judge who only ever hears the ledger would find everything right.
abort "ClickHouse does not answer for new shops: is the feed running?" unless shops.all? { |shop| from_clickhouse.call(shop) { true } }
heard.clear
stop_at = now.call + SECONDS

payers = wallets.map do |wallet_id|
  Thread.new do
    count = 0
    while now.call < stop_at
      shop = shops.sample
      amount = rand(1_00..20_00)
      once = key.call
      again.call { Wallet.fund_for_test(db, actor: "drill", key: "#{once}f", wallet_id:, amount: usd.call(500_00)) } if (count % 20).zero?
      order_id = again.call do
        Orders.create(db, actor: "drill", key: once, merchant_id: shop[:id], intent: "CAPTURE", amount: usd.call(amount))["id"]
      end
      move.call(shop, { orders: 1, sales: amount }) { Payments.pay_with_wallet(db, actor: "drill", key: once, order_id:, wallet_id:) }
      if rand < 0.2
        back = rand(1..amount)
        move.call(shop, { refunds: back }) { Refunds.create_for_order(db, actor: "drill", key: once, order_id:, amount: usd.call(back)) }
      end
      count += 1
    end
    count
  end
end

readers = Array.new(READERS) do
  Thread.new do
    count = 0
    while now.call < stop_at
      shop = shops.sample
      sure = seen.call(shop, :sure)
      began = now.call
      found = again.call { whole.call(shop) }[:totals]
      times << (now.call - began)
      asked = seen.call(shop, :asked)
      %i[orders sales refunds].each do |name|
        next if found[name].between?(sure[name], asked[name])

        problems << "after #{(began - stop_at + SECONDS).round(1)} s #{Thread.current[:heard]} said #{name} #{found[name]}, " \
                    "not #{sure[name]} to #{asked[name]}, of #{shop[:id]}"
      end
      count += 1
    end
    count
  end
end
paid = payers.sum(&:value)
asked = readers.sum(&:value)
sources = Array.new(heard.size) { heard.pop }.tally

# Once it is quiet, ClickHouse has to answer for all of them, and say what the ledger says.
settled = shops.all? do |shop|
  from_clickhouse.call(shop) do |copy|
    Reports::Analytics.client = nil
    ledger = again.call { whole.call(shop) }
    Reports::Analytics.use_clickhouse
    problems << "in the end ClickHouse says #{copy[:totals]}, the ledger #{ledger[:totals]}" unless copy == ledger
    true
  end
end
problems << "ClickHouse answered only #{sources['clickhouse'].to_i} reports" if sources["clickhouse"].to_i < 50
problems << "ClickHouse did not come back within 90 seconds" unless settled

sorted = Array.new(times.size) { times.pop }.sort
puts "#{paid} sales and #{asked} reports of them in #{SECONDS.round} s, from: #{sources.sort.to_h}"
puts "a report took #{(sorted[sorted.size / 2] * 1000).round} ms, the slowest #{(sorted.last * 1000).round} ms"
if problems.empty?
  puts "RIGHT: every report had every confirmed sale and no other, and in the end both agree to the cent"
else
  puts "WRONG #{problems.size} times, such as:", Array.new([problems.size, 8].min) { problems.pop }
  exit 1
end
