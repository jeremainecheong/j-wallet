# frozen_string_literal: true

# The reports' copy in ClickHouse, filled without Kafka. Used where
# CLICKHOUSE_URL is set; without it those checks are left out.
module ClickhouseHelpers
  ANALYTICS = Reports::Analytics
  QUIET = Logger.new(File::NULL)

  def clickhouse = @clickhouse ||= ANALYTICS::Client.from_env

  # A new start, with the shops as they are now. What happens afterwards is only in the ledger, until `caught_up`.
  def fill_clickhouse(*merchant_ids)
    epoch = ANALYTICS::Epoch.start(db, { 0 => 0 }, reason: "spec") { ANALYTICS::Store.new(clickhouse, it).create }
    store = ANALYTICS::Store.new(clickhouse, epoch)
    store.drop_others
    loader = ANALYTICS::Loader.new(db, client: clickhouse, log: QUIET)
    merchant_ids.each { loader.load(store, it) }
    caught_up(epoch)
    store
  end

  def caught_up(epoch) = ANALYTICS::Epoch.reach(db, epoch, { 0 => [1, ANALYTICS::Epoch.now(db)] })

  # What the block returns when ClickHouse answers. Fails when it had to be the ledger.
  def from_clickhouse
    heard = []
    ANALYTICS.observer = Object.new.tap { |ear| ear.define_singleton_method(:answered) { |*said| heard << said } }
    ANALYTICS.client = clickhouse.with(seconds: 10)
    result = yield
    raise "the ledger answered: #{heard}" unless heard.any? && heard.all? { it.first == "clickhouse" }

    result
  ensure
    ANALYTICS.client = nil
    ANALYTICS.observer = ANALYTICS::Silent
  end
end
