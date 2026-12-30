# frozen_string_literal: true

# Moves a busy shop between two CockroachDB clusters, there and back, while
# customers pay it, and checks every cent afterwards. How to run it, and what
# it proves: test/move/README.md.
#
#   drill.rb calm|kills [REPORT.json]
#
#   calm    several round trips. Nobody may see an error.
#           RECORDING=file.json also writes down when everything happened.
#   kills   the mover is killed before every step of a switch, in both
#           directions, and core now and then. Nobody may lose a cent.
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
ENV["RISK_MODE"] ||= "observe"
require "fileutils"
require "json"
require "securerandom"
require "socket"
require "jwallet/core"
require_relative "traffic"
require_relative "history"
require_relative "recording"

class Drill
  TOKEN = SecureRandom.hex(16)
  PORTS = [50_071, 50_072].freeze
  LOGS = ENV.fetch("LOGS", "/tmp/move-drill")
  STEPS = %w[close drain check open record].freeze

  def initialize(mode)
    @mode = mode
    @home = Jwallet::Core.db
    @second = Placement::Clusters.others.first&.db or abort("set SECOND_DATABASE_URL")
    @children = {}
    @killed = []
    FileUtils.mkdir_p(LOGS)
  end

  def run
    prepare
    PORTS.each { start_core(it) }
    traffic = Traffic.new(PORTS, token: TOKEN, shops: { @busy => rate("BUSY", 15), @quiet => rate("QUIET", 5) },
                                 wallets: @wallets, poor: @poor)
    begun = Time.now
    sleep(seconds("BEFORE", 8))
    @mode == "kills" ? kills : calm
    sleep(3)
    traffic.stop
    report(traffic, begun)
  ensure
    # So that the next mover does not go on looking after this shop.
    @home[Placement::Plan::SHOPS].where(merchant_id: @busy).delete
    @children.each_value { Process.kill(:KILL, it) rescue nil } # rubocop:disable Style/RescueModifier
  end

  private

  def prepare
    say "making the shops, the customers and #{Integer(ENV.fetch('HISTORY', '20000'))} old sales"
    @busy, @quiet = Array.new(2) { shop }
    @wallets = Array.new(60) { Thread.new { wallet(10_000_000) } }.map(&:value)
    @poor = wallet(0)
    @owed = Placement.differences(@home, @busy)[:owed] # by what ran here before
    @history = History.new(@home, @busy, wallet(1_000)).write(Integer(ENV.fetch("HISTORY", "20000")))
  end

  def calm
    say "copying the shop to the second cluster and moving it"
    start_mover
    Integer(ENV.fetch("ROUNDS", "5")).times do
      %w[second home].each do |to|
        move(to)
        sleep(seconds("STAY", 4))
      end
    end
  end

  # Every step a mover can die before, both ways.
  def kills
    start_mover
    move("second")
    move("home")
    %w[second home].cycle.first(STEPS.size * 2).each_with_index do |to, i|
      step = STEPS[i / 2]
      stop(:mover)
      start_mover(dies_at: step)
      Placement.move(@home, merchant_id: @busy, to:)
      died = Process.wait2(@children.delete(:mover)).last.termsig == 9 && now
      opened = wait_for("a cluster to be open") { Placement::Gate.new(@home, @busy).live }
      @killed << { step:, to:, open_again_on: opened.name, ms_after_the_kill: ((now - died) * 1000).round }
      kill_core(PORTS[(i / 2) % 2]) if i.odd?
      start_mover
      move(to)
    end
  end

  def move(to)
    Placement.move(@home, merchant_id: @busy, to:)
    wait_for("the shop to be on #{to}") { Placement::Gate.new(@home, @busy).live&.name == to }
    say "the shop lives on #{to}"
  end

  # -- what is run ----------------------------------------------------------------

  def start_core(port)
    start(:"core#{port}", { "CORE_GRPC_PORT" => port.to_s, "CORE_TOKEN_EDGE_API" => TOKEN }, "ruby/core/bin/core")
    wait_for("core on #{port}") { TCPSocket.new("127.0.0.1", port).close || true rescue false } # rubocop:disable Style/RescueModifier
  end

  def kill_core(port)
    stop(:"core#{port}")
    say "killed core on #{port}"
    start_core(port)
  end

  def start_mover(dies_at: nil) = start(:mover, { "MOVER_DIES_AT" => dies_at }, "test/move/mover.rb")

  def start(name, env, script)
    log = "#{LOGS}/#{name}.log"
    @children[name] = Process.spawn(env, "ruby", script, chdir: File.expand_path("../..", __dir__), %i[out err] => [log, "a"])
  end

  # SIGKILL: nothing gets to say goodbye.
  def stop(name)
    pid = @children.delete(name) or return
    Process.kill(:KILL, pid)
    Process.wait(pid)
  end

  # -- what came of it ------------------------------------------------------------

  def report(traffic, begun)
    calls = Array.new(traffic.calls.size) { traffic.calls.pop }
    sales = Array.new(traffic.sales.size) { traffic.sales.pop }
    wrong = Array.new(traffic.wrong.size) { traffic.wrong.pop } + (calls.map(&:answer).tally.except("ok").map { |answer, times| "#{times} times #{answer}" }) + check(sales)
    switches = @home[Placement::Switch::TABLE].where(merchant_id: @busy).order(:created_at).all
    result = { mode: @mode, seconds: (Time.now - begun).round, wrong:, paid: sales.size, requests: calls.size,
               repeated: calls.reject { it.repeats.empty? }.map { [it.kind, it.repeats.first[0, 60]].join(" ") }.tally, refunds: sales.count { it.refunded.positive? },
               switches: switches.map { it.slice(:from_cluster, :to_cluster, :outcome, :closed_ms).merge(detail: JSON.parse(it[:detail])) },
               kills: @killed, import: events("import.done"), compare: events("compare.same").size,
               milliseconds: latencies(calls, switches) }
    puts JSON.pretty_generate(result)
    File.write(ARGV[1], JSON.pretty_generate(result)) if ARGV[1]
    record(calls, switches, begun) if ENV["RECORDING"]
    exit(1) if wrong.any?
  end

  # p50, p99 and the longest, for the busy shop by where it was, and for the shop next door.
  def latencies(calls, switches)
    pauses = switches.map { |row| (row[:created_at] - (row[:closed_ms] / 1000.0) - 0.05)..row[:created_at] }
    switched = switches.select { it[:outcome] == "SWITCHED" }
    calls.select { it.kind == :pay }.group_by do |call|
      next "the shop next door" if call.shop == @quiet
      next "during a switch" if pauses.any? { it.begin <= call.at + call.seconds && it.end >= call.at }

      place = switched.reverse.find { it[:created_at] <= call.at }&.fetch(:to_cluster) || "home, before"
      place == "home, before" ? place : "on #{place}"
    end.transform_values do |group|
      times = group.map { (it.seconds * 1000).round }.sort
      { payments: times.size, p50: times[times.size / 2], p99: times[(times.size * 0.99).floor], longest: times.last }
    end
  end

  # What the customers were told, against the books of both clusters.
  def check(sales)
    wait_for("payments and refunds under way to be settled") { nothing_under_way? }
    wait_for("the copy to catch up") { differences.empty? }
    [@quiet, @busy].flat_map { |shop| check_shop(shop, sales.select { it.shop == shop }) } + check_wallets(sales) + check_books
  end

  def differences = Placement.differences(@home, @busy).reject { |what, found| what == :owed && found == @owed }

  def nothing_under_way?
    @home[Placement::Crossing::TABLE].where(status: "SENT").empty? &&
      @second[Placement::Homecoming::TABLE].where(arrived_at: nil).empty?
  end

  def check_shop(shop, sales)
    Placement.read(@home, merchant_id: shop) do |cluster|
      paid = cluster.db[Payments::TABLE].join(Orders::TABLE, id: :order_id).where(merchant_id: shop)
                                        .select_map([Sequel[:payments][:id], Sequel[:payments][:amount]]).to_h
      told = sales.to_h { [it.payment, it.amount] }
      old = shop == @busy ? @history : { sales: 0, pending: 0 }
      pending = old[:pending] + sales.sum { it.amount - it.fee - it.refunded }
      found = Funds.merchant_pending_balance(cluster.db, shop, "USD")
      [("payments that customers know of are gone: #{(told.keys - paid.keys).first(3)}" if (told.keys - paid.keys).any?),
       ("payments no customer knows of: #{paid.size - told.size - old[:sales]}" if paid.size != told.size + old[:sales]),
       ("a payment has another amount" if told.any? { |id, amount| paid[id] && paid[id] != amount }),
       ("the shop has #{found}, not #{pending}" if found != pending)].compact
    end
  end

  def check_wallets(sales)
    spent = sales.group_by(&:wallet).transform_values { |list| list.sum { it.amount - it.refunded } }
    @wallets.filter_map do |id|
      expected = 10_000_000 - spent.fetch(id, 0)
      found = Wallet.balance(@home, id).amount_minor
      "a wallet has #{found}, not #{expected}" if found != expected
    end
  end

  # The same checks on both: every journal adds up to zero, every balance is
  # the sum of its postings. Then what the clusters owe each other.
  def check_books
    [["home", @home], ["second", @second]].flat_map do |name, db|
      uneven = db["SELECT count(*) AS n FROM (SELECT 1 FROM ledger.postings GROUP BY journal_id HAVING sum(amount) <> 0)"].get(:n)
      off = db[<<~SQL].get(:n)
        SELECT count(*) AS n FROM (
          SELECT ledger_account_id, sum(amount) AS amount FROM (
            SELECT ledger_account_id, amount FROM ledger.balances UNION ALL
            SELECT ledger_account_id, amount FROM ledger.balance_shards UNION ALL
            SELECT ledger_account_id, -amount FROM ledger.postings)
          GROUP BY ledger_account_id HAVING sum(amount) <> 0)
      SQL
      ["#{name}: #{uneven} journals do not add up to zero", "#{name}: #{off} balances are not the sum of their postings"]
        .zip([uneven, off]).filter_map { |text, n| text if n.positive? }
    end + differences.map { |what, found| "#{what} differ: #{found}" }
  end

  # For the page at /demo/move.
  def record(calls, switches, begun)
    log = File.readlines("#{LOGS}/mover.log").map { JSON.parse(it) rescue {} } # rubocop:disable Style/RescueModifier
    events = log.select { it["merchant_id"] == @busy }
    File.write(ENV["RECORDING"], "#{JSON.generate(Recording.new(calls:, switches:, events:, busy: @busy, begun:).to_h)}\n")
  end

  def events(name)
    Dir["#{LOGS}/mover.log"].flat_map { File.readlines(it) }.filter_map do |line|
      fact = JSON.parse(line)
      fact.slice("rows", "seconds") if fact["event"] == name && fact["merchant_id"] == @busy
    rescue JSON::ParserError
      nil
    end
  end

  # -- odds and ends --------------------------------------------------------------

  def shop
    id = Merchants.create(@home, actor: "drill", key: SecureRandom.uuid, name: "Drill Shop", fee_bps: 290).fetch("merchant_id")
    Onboarding.verify_for_test(@home, actor: "drill", key: SecureRandom.uuid, merchant_id: id)
    id
  end

  def wallet(amount)
    owner = SecureRandom.uuid
    Identity.verify_for_test(@home, actor: "drill", key: SecureRandom.uuid, buyer_id: owner)
    Wallet.open(@home, owner_id: owner, currency: "USD").tap do |id|
      money = Jwallet::Shared::Money.new(amount_minor: amount, currency: "USD")
      Wallet.fund_for_test(@home, actor: "drill", key: SecureRandom.uuid, wallet_id: id, amount: money) if amount.positive?
    end
  end

  def wait_for(what, limit: 90)
    deadline = now + limit
    until (found = yield)
      raise "waited #{limit} s for #{what}" if now > deadline

      @children.each { |name, pid| raise "#{name} stopped by itself: #{LOGS}/#{name}.log" if Process.wait(pid, Process::WNOHANG) }

      sleep(0.02)
    end
    found
  end

  def rate(name, default) = Float(ENV.fetch("#{name}_PER_SECOND", default))
  def seconds(name, default) = Float(ENV.fetch(name, default))
  def say(text) = warn("#{Time.now.strftime('%T')} #{text}")
  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

abort("usage: drill.rb calm|kills [REPORT.json]") unless %w[calm kills].include?(ARGV[0])
Drill.new(ARGV[0]).run
