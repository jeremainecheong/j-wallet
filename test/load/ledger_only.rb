# frozen_string_literal: true

# How many payments a second the ledger itself can record in CockroachDB: only journals, lines and balances, without orders,
# fraud checks, events or keys. For a fair comparison with the ledger engine, which does no more than this either
# (docs/scorecard.md). Uses core's own Ledger.book, with as many payments in a transaction as GROUP says.
#
#   cd ruby/core && GROUP=100 LANES=4 SECONDS=10 bundle exec ruby ../../test/load/ledger_only.rb
#   TIMES=FILE  also writes how many were recorded after each 20 ms, for /demo/race

require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core"

GROUP = Integer(ENV.fetch("GROUP", "100"))
LANES = Integer(ENV.fetch("LANES", "4"))
RUNS_FOR = Float(ENV.fetch("SECONDS", "10"))
BUYERS = Integer(ENV.fetch("BUYERS", "10000"))
SHOPS = 200

def transaction(&) = Jwallet::Shared::Db.transaction(DB, &)

def accounts(count, purpose, non_negative)
  ids = Array.new(count) { SecureRandom.uuid }
  ids.each_slice(1000) do |slice|
    transaction do
      rows = slice.map { { id: it, owner_type: "wallet", owner_id: it, purpose:, currency: "USD", non_negative: } }
      DB[Ledger::ACCOUNTS].multi_insert(rows)
      DB[Ledger::BALANCES].multi_insert(slice.map { { ledger_account_id: it } })
    end
  end
  ids
end

# One transaction. entries: a list of journals' lines.
def record(kind, entries)
  transaction do
    book = Ledger.book(DB)
    book.hold(entries.flat_map { |lines| lines.map(&:first) })
    entries.each { book.post(kind:, reference_type: "bench", reference_id: SecureRandom.uuid, currency: "USD", entries: it) }
    book.write!
  end
end

# One process per lane, because Ruby runs one thread at a time.
def lane(buyers, shops, fees, until_)
  Jwallet::Core.db = nil
  Object.send(:remove_const, :DB)
  Object.const_set(:DB, Jwallet::Shared::Db.connect(max_connections: 1))
  waits = []
  while Process.clock_gettime(Process::CLOCK_MONOTONIC) < until_
    entries = Array.new(GROUP) do
      amount = rand(100...10_000)
      [[buyers.sample, -amount], [shops.sample, amount - (amount / 50)], [fees, amount / 50]]
    end
    began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    record("bench_payment", entries)
    ended = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    waits << [ended - began, ended]
  end
  waits
end

DB = Jwallet::Core.db
fees, funds = accounts(2, "bench_platform", false)
shops = accounts(SHOPS, "bench_shop", false)
buyers = accounts(BUYERS, "bench_buyer", true)
buyers.each_slice(500) { |slice| record("bench_funds", slice.map { [[funds, -(10**9)], [it, 10**9]] }) }
DB.disconnect

start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
# Lanes never share a buyer, so none waits for another's lock: as kind to the database as can be.
readers = buyers.each_slice((BUYERS / LANES.to_f).ceil).map do |own|
  reader, writer = IO.pipe
  fork do
    writer.write(Marshal.dump(lane(own, shops, fees, start + RUNS_FOR)))
    writer.close
    exit!(0)
  end
  writer.close
  reader
end
done = readers.flat_map { Marshal.load(it.read) } # rubocop:disable Security/MarshalLoad -- from our own processes
took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
waits = done.map(&:first).sort
if ENV["TIMES"]
  ticks = done.map { |_, ended| ((ended - start) / 0.02).floor }.tally
  counts = (0..ticks.keys.max).reduce([]) { |all, tick| all << ((all.last || 0) + (ticks.fetch(tick, 0) * GROUP)) }
  File.write(ENV["TIMES"], JSON.generate({ every: 20, counts: }))
end
puts format("%<lanes>d lanes, %<group>4d payments in a transaction: %<rate>6d payments/s; " \
            "a transaction takes %<median>.1f / %<slow>.1f ms",
            lanes: LANES, group: GROUP, rate: waits.size * GROUP / took, median: 1000 * waits[waits.size / 2],
            slow: 1000 * waits[(waits.size * 0.99).to_i])
