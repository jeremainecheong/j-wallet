# frozen_string_literal: true

# Runs inside a pod of a webhook worker, for test/recovery/queue_drill.sh.
#   sales.rb open SHOPS URL   shops that want webhooks at URL; the last of them never answers
#   sales.rb sell SECONDS PER_SECOND [SHOP]   their sales, as the events a payment writes
#   sales.rb left             how many of their webhooks are in each state
#   sales.rb close            takes the shops' webhooks away again
$LOAD_PATH.unshift("/app/webhook_dispatcher/lib")
require "json"
require "jwallet/webhook_dispatcher"

include Jwallet::WebhookDispatcher # rubocop:disable Style/MixinUsage

NAME = "queue drill"
DB = Jwallet::WebhookDispatcher.db
MERCHANTS = Sequel[:onboarding][:merchants]
def shops = DB[MERCHANTS].where(Sequel.like(:name, "#{NAME} %")).order(:name).select_map(:id)
def endpoints = DB[Tables::ENDPOINTS].where(merchant_id: shops)

# Shops of an earlier run must not sell in this one, also when that run was cut short.
def close
  ids = shops
  endpoints.update(status: "DISABLED")
  DB[MERCHANTS].where(id: ids).update(name: "Closed #{NAME}")
end

SELL = <<~SQL
  INSERT INTO integration.outbox (topic, partition_key, event_type, payload)
  SELECT 'jwallet.payments.v1', gen_random_uuid()::STRING, 'order.completed',
         jsonb_build_object('merchant_id', (?::STRING[])[1 + n % ?], 'order_id', gen_random_uuid(),
                            'written_at', extract(epoch FROM clock_timestamp()))
    FROM generate_series(1, ?) AS n
SQL

command, *args = ARGV
case command
when "open"
  close
  count = Integer(args[0])
  count.times do |n|
    id = SecureRandom.uuid
    DB[MERCHANTS].insert(id:, name: format("#{NAME} %04d", n))
    Endpoints.create(DB, merchant_id: id, url: args[1] + (n == count - 1 ? "/hang" : "/"))
  end
when "sell"
  seconds, rate = args.first(2).map { Integer(it) }
  # The one that hangs sells nothing here, unless it is asked for.
  ids = args[2] == "hanging" ? shops.last(1) : shops[..-2]
  puts seconds * 2 * (rate / 2)
  $stdout.flush
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  (seconds * 2).times do |half|
    DB.fetch(SELL, Sequel.pg_array(ids, :text), ids.size, rate / 2).insert
    sleep([started + ((half + 1) / 2.0) - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0].max)
  end
when "left"
  ids = endpoints.select_map(:id)
  puts JSON.generate(DB[Tables::DELIVERIES].where(endpoint_id: ids).group_and_count(:status).as_hash(:status, :count))
when "close"
  close
end
