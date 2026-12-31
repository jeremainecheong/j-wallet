# frozen_string_literal: true

# A service at work, as Ruby services are: moves money between rows from several threads through Jwallet::Shared::Db,
# and follows what changes in a stream of its own. Prints a line for each thing it did: when, what, how long, as whom.
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/gems/jwallet-shared/lib", __dir__))
require "jwallet/shared"
require_relative "../../ruby/core/packs/ledger_log/app/services/ledger_log/feed"

$stdout.sync = true
stop = false
%w[INT TERM].each { |signal| trap(signal) { stop = true } }
say = ->(what, began, detail) { puts "#{format('%.3f', began.to_f)} #{what} #{((Time.now - began) * 1000).round(1)} #{detail}" }

db = Jwallet::Shared::Db.connect(max_connections: 6)
workers = Array.new(4) do |i|
  Thread.new do
    until stop
      began = Time.now
      begin
        from, to = Array.new(2) { (i * 50) + rand(1..50) }
        user = Jwallet::Shared::Db.transaction(db) do
          db[:drill].where(id: [from, to].uniq.sort).for_update.all
          db[:drill].where(id: from).update(amount: Sequel[:amount] - 1)
          db[:drill].where(id: to).update(amount: Sequel[:amount] + 1)
          db.get(Sequel.lit("session_user"))
        end
        # Reports read a moment in the past, when a user made just now did not exist yet.
        past = db.get(Sequel.lit("(SELECT sum(amount) FROM drill) FROM (VALUES (1)) AS OF SYSTEM TIME '-3s'"))
        raise Sequel::Error, "the sum was #{past}" unless past == 20_000

        say.call("ok", began, user)
      rescue Sequel::Error => e
        say.call("error", began, "#{e.class} #{e.message.lines.first&.strip}")
      end
      sleep 0.02
    end
  end
end

feed = Thread.new do
  cursor = db.get(Sequel.lit("cluster_logical_timestamp()::STRING"))
  until stop
    began = Time.now
    begin
      LedgerLog::Feed.new(Jwallet::Shared::Db.connect(max_connections: 1), table: "drill").follow(cursor) do |kind, value|
        next unless kind == :resolved

        say.call("stream", began, value)
        cursor = value
        began = Time.now
      end
    rescue PG::Error, Sequel::Error => e
      say.call("stream-error", began, "#{e.class} #{e.message.lines.first&.strip}")
      sleep 1
    end
  end
end
sleep 0.1 until stop
workers.each(&:join)
feed.kill
