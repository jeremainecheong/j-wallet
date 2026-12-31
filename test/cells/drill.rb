# frozen_string_literal: true

# Three cells with customers. How to run it, and what it proves: test/cells/README.md.
#
#   drill.rb break|busy [REPORT.json]
#
#   break   cell a is killed, then frozen, then only its database is frozen.
#           Customers who have nothing to do with it may not notice.
#   busy    cell a gets more customers than its database can serve well.
#           Shops must leave by themselves until it is well again.
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
ENV["RISK_MODE"] ||= "observe"
require "fileutils"
require "json"
require "securerandom"
require "socket"
TOKEN = SecureRandom.hex(16)
URLS = ENV.fetch("CELL_DATABASES").split.to_h { it.split("=", 2) }.freeze
METRICS = ENV.fetch("CELL_METRICS").split.to_h { it.split("=", 2) }.freeze
PORTS = URLS.keys.each_with_index.to_h { |cell, i| [cell, 50_081 + i] }.freeze
ENV["CORE_TOKEN_EDGE_API"] = TOKEN
ENV["CORE_CELLS"] = PORTS.map { |cell, port| "#{cell}=127.0.0.1:#{port}" }.join(" ")
ENV["CELL"] = URLS.keys.first
ENV["DATABASE_URL"] = URLS.values.first
require "jwallet/core"
require "jwallet/core/database_load"
require_relative "crowd"
require_relative "../move/books"

class Drill
  LOGS = ENV.fetch("LOGS", "/tmp/cells-drill")
  WALLET = 10_000_000
  # customers: how many arrive each second in each cell. local: how many of a hundred have their wallet in
  # the cell they shop in.
  SIZES = { "break" => { shops: 3, customers: 6, local: 80 }, "busy" => { shops: 8, customers: 3, local: 34 } }.freeze
  BROKEN = URLS.keys.first

  def initialize(mode)
    @mode = mode
    @dbs = URLS.transform_values { Jwallet::Shared::Db.connect(it, max_connections: 8) }
    @children = {}
    @events = []
    FileUtils.rm_rf(LOGS)
    FileUtils.mkdir_p(LOGS)
  end

  def run
    prepare
    URLS.each_key { start(it) }
    @begun = Time.now
    @customers = Crowd.new(@shops, @wallets, local: size("LOCAL", :local))
    sleep(seconds("WARM", 5))
    @mode == "break" ? break_a_cell : overload_a_cell
    @customers.stop
    report
  ensure
    docker("unpause", BROKEN) if @frozen
    @children.each_value { |pid| Process.kill(:KILL, pid) rescue nil } # rubocop:disable Style/RescueModifier
  end

  private

  def prepare
    say "making shops and customers in #{URLS.size} cells"
    each_cell { |db| db[Placement::Plan::SHOPS].delete }
    @owed = owed
    per_cell = size("SHOPS", :shops)
    rate = size("PER_SECOND", :customers)
    @shops = each_cell { |db, cell| Array.new(per_cell) { |i| Crowd::Shop.new(shop(db), cell, rate * (i + 1.0) / (per_cell * (per_cell + 1) / 2)) } }.values.flatten
    # Enough of them that nobody waits for somebody else who pays from the same wallet.
    @wallets = each_cell { |db, cell| in_parallel(8) { made_in(cell) { Array.new(20) { wallet(db) } } } }
  end

  # -- a cell breaks ----------------------------------------------------------------

  def break_a_cell
    phase("before") { sleep(seconds("BEFORE", 12)) }
    long = seconds("BROKEN", 12)
    broken("killed", long, -> { kill(BROKEN) }, -> { revive(BROKEN) })
    broken("frozen", long, -> { freeze_all(:STOP) }, -> { freeze_all(:CONT) })
    broken("database frozen", long, -> { freeze_database("pause") }, -> { freeze_database("unpause") })
    phase("after") { sleep(seconds("AFTER", 8)) }
  end

  def broken(name, long, break_it, mend)
    phase(name) do
      break_it.call
      sleep(long)
    end
    phase("mending") do
      mend.call
      wait_for("cell #{BROKEN} to be back") { @dbs[BROKEN].get(1) && core?(BROKEN) }
      sleep(seconds("BETWEEN", 6))
    end
  end

  def kill(cell)
    %w[core mover].each { stop("#{it}-#{cell}") }
    docker("kill", cell)
  end

  def revive(cell)
    docker("start", cell)
    wait_for("the database of #{cell}") { @dbs[cell].get(1) rescue false } # rubocop:disable Style/RescueModifier
    start(cell)
  end

  def freeze_all(signal)
    %w[core mover].each { Process.kill(signal, @children.fetch("#{it}-#{BROKEN}")) }
    freeze_database(signal == :STOP ? "pause" : "unpause")
  end

  def freeze_database(how)
    docker(how, BROKEN)
    @frozen = how == "pause"
  end

  # -- a cell is too busy -----------------------------------------------------------

  def overload_a_cell
    watch = Thread.new { watch_load }
    phase("before") { sleep(seconds("BEFORE", 15)) }
    mine = @shops.select { it.cell == BROKEN }
    phase("rush") do
      say "#{ENV.fetch('RUSH', '6')} times as many customers at the shops of cell #{BROKEN}"
      mine.each { it.rate *= Float(ENV.fetch("RUSH", "6")) }
      wait_for("a shop to leave", limit: 120) { moves.any? }
      wait_for("the last shop to leave", limit: 240) { Time.now - moves.last[:created_at] > seconds("SETTLED", 30) }
    end
    phase("after") { sleep(seconds("AFTER", 20)) }
    watch.kill
  end

  def watch_load
    gauges = METRICS.transform_values { Jwallet::Core::DatabaseLoad.new(it) }
    loop do
      @load ||= []
      @load << { at: (Time.now - @begun).round(1), **gauges.transform_values { it.call&.round(2) } }
      sleep(5)
    end
  end

  def moves = @dbs[BROKEN][Placement::Switch::TABLE].where(merchant_id: @shops.map(&:id), outcome: "SWITCHED").order(:created_at).all

  # -- what is run --------------------------------------------------------------------

  def start(cell)
    env = { "CELL" => cell, "DATABASE_URL" => URLS.fetch(cell), "CORE_GRPC_PORT" => PORTS.fetch(cell).to_s,
            "CELL_METRICS_URL" => METRICS.fetch(cell), "CELL_BALANCE" => @mode == "busy" ? "on" : "off" }
    spawn_child("core-#{cell}", env, "ruby/core/bin/core")
    spawn_child("mover-#{cell}", env, "ruby/core/bin/mover")
    wait_for("core of #{cell}") { core?(cell) }
  end

  def core?(cell)
    TCPSocket.new("127.0.0.1", PORTS.fetch(cell)).close.nil?
  rescue SystemCallError
    false
  end

  def spawn_child(name, env, script)
    @children[name] = Process.spawn(env, "ruby", script, chdir: File.expand_path("../..", __dir__), %i[out err] => ["#{LOGS}/#{name}.log", "a"])
  end

  def stop(name)
    pid = @children.delete(name)
    Process.kill(:KILL, pid)
    Process.wait(pid)
  end

  def docker(command, cell) = system("docker", command, "jwallet-cell-#{cell}", out: File::NULL, exception: true)

  def phase(name)
    from = Time.now
    say name
    yield
    @events << { name:, from:, to: Time.now }
  end

  # -- what came of it ----------------------------------------------------------------

  def report
    visits, sales, wrong = [@customers.visits, @customers.sales, @customers.wrong].map { |queue| Array.new(queue.size) { queue.pop } }
    wrong += visits.map(&:answer).tally.except("ok").map { |answer, times| "#{times} times #{answer}" }
    wrong += check(sales)
    result = { mode: @mode, wrong:, visits: visits.size, paid: sales.size, refunds: sales.count { it.refunded.positive? },
               phases: @events.map { |event| { name: event[:name], seconds: (event[:to] - event[:from]).round(1), **seen(visits, event) } } }
    result.merge!(load: @load, moves: moves.map { { at: (it[:created_at] - @begun).round(1), to: it[:to_cluster], closed_ms: it[:closed_ms] } }) if @mode == "busy"
    puts JSON.pretty_generate(result)
    File.write(ARGV[1], JSON.pretty_generate(result)) if ARGV[1]
    record(visits, wrong) if ENV["RECORDING"]
    exit(1) if wrong.any? || noticed?(visits)
  end

  # By what the customer needed: nothing of the broken cell, their wallet, or the shop.
  def seen(visits, event)
    visits.select { it.at >= event[:from] && it.at < event[:to] }.group_by { needs(it) }.sort.to_h.transform_values do |group|
      times = group.map { (it.seconds * 1_000).round }.sort
      { visits: group.size, first_try: group.count { it.first.nil? }, p50: times[times.size / 2], p99: times[(times.size * 0.99).floor],
        longest: times.last, heard: group.filter_map(&:first).tally.max_by(2, &:last).to_h }.reject { |_, v| v == {} }
    end
  end

  def needs(visit)
    return "shop in #{BROKEN}" if visit.shop.cell == BROKEN

    visit.wallet_cell == BROKEN ? "wallet in #{BROKEN}" : "the others"
  end

  # Whoever has nothing to do with the broken cell must have got an answer at the first try, at any time.
  def noticed?(visits) = @mode == "break" && visits.any? { needs(it) == "the others" && it.first }

  def check(sales)
    wait_for("payments and refunds on their way") do
      each_cell { |db| db[Placement::Crossing::TABLE].where(status: "SENT").empty? && db[Placement::Homecoming::TABLE].where(arrived_at: nil).empty? }.values.all?
    end
    wait_for("the copies to catch up") { owed == @owed }
    @shops.filter_map { |shop| check_shop(shop, sales.select { it.shop.equal?(shop) }) } + check_wallets(sales) + each_cell { |db, cell| Books.wrong(cell, db) }.values.flatten
  end

  def check_shop(shop, sales)
    open = @dbs.select { |_, db| db[Merchants::TABLE].where(id: shop.id).get(:lives_here) }
    return "a shop is open in #{open.size} cells" if open.size != 1

    db = open.values.first
    paid = db[Payments::TABLE].join(Orders::TABLE, id: :order_id).where(merchant_id: shop.id)
                              .select_map([Sequel[:payments][:id], Sequel[:payments][:amount]]).to_h
    return "payments and what customers were told differ" if paid != sales.to_h { [it.payment, it.amount] }

    due = sales.sum { it.amount - it.fee - it.refunded }
    found = Funds.merchant_pending_balance(db, shop.id, "USD")
    "a shop has #{found}, not #{due}" if found != due
  end

  def check_wallets(sales)
    spent = sales.group_by(&:wallet).transform_values { |list| list.sum { it.amount - it.refunded } }
    @wallets.flat_map do |cell, ids|
      ids.filter_map do |id|
        found = Wallet.balance(@dbs[cell], id).amount_minor
        "a wallet has #{found}, not #{WALLET - spent.fetch(id, 0)}" if found != WALLET - spent.fetch(id, 0)
      end
    end
  end

  def owed = Placement::Audit.owed(*@dbs.values)

  # For the page at /demo/cells: [ms since the start, shop, wallet's cell, ms until known, needed a second try]
  def record(visits, wrong)
    ms = ->(time) { ((time - @begun) * 1_000).round }
    cells = URLS.keys
    log = { recorded: @begun.strftime("%F"), wrong: wrong.size, mode: @mode, cells:, shops: @shops.map { { cell: it.cell } },
            phases: @events.map { { name: it[:name], from: ms[it[:from]], to: ms[it[:to]] } },
            visits: visits.sort_by(&:at).map { [ms[it.at], @shops.index(it.shop), cells.index(it.wallet_cell), (it.seconds * 1_000).round, it.first ? 1 : 0] } }
    if @mode == "busy"
      numbers = @shops.each_with_index.to_h { |shop, i| [shop.id, i] }
      log.merge!(load: @load, moves: moves.map { { at: ms[it[:created_at]], shop: numbers[it[:merchant_id]], to: it[:to_cluster], closed: it[:closed_ms] } })
    end
    File.write(ENV["RECORDING"], "#{JSON.generate(log)}\n")
  end

  # -- odds and ends ------------------------------------------------------------------

  # Runs the block for every cell as if this process belonged to it. {cell => what it returned}
  def each_cell = @dbs.to_h { |cell, db| [cell, made_in(cell) { yield db, cell }] }
  def made_in(cell, &) = Jwallet::Shared::Ids.made_in(Jwallet::Shared::Ids.mark(cell), &)
  def in_parallel(threads, &) = Array.new(threads) { Thread.new(&) }.flat_map(&:value)

  def shop(db)
    id = Merchants.create(db, actor: "drill", key: SecureRandom.uuid, name: "Drill Shop", fee_bps: 290).fetch("merchant_id")
    Onboarding.verify_for_test(db, actor: "drill", key: SecureRandom.uuid, merchant_id: id)
    id
  end

  def wallet(db)
    owner = SecureRandom.uuid
    Identity.verify_for_test(db, actor: "drill", key: SecureRandom.uuid, buyer_id: owner)
    Wallet.open(db, owner_id: owner, currency: "USD").tap do |id|
      Wallet.fund_for_test(db, actor: "drill", key: SecureRandom.uuid, wallet_id: id, amount: Jwallet::Shared::Money.new(amount_minor: WALLET, currency: "USD"))
    end
  end

  def wait_for(what, limit: 60)
    deadline = Time.now + limit
    until (found = yield)
      raise "waited #{limit} s for #{what}" if Time.now > deadline

      sleep(0.05)
    end
    found
  end

  def size(name, kind) = Integer(ENV.fetch(name, SIZES.fetch(@mode).fetch(kind)))
  def seconds(name, default) = Float(ENV.fetch(name, default))
  def say(text) = warn("#{Time.now.strftime('%T')} #{text}")
end

abort("usage: drill.rb break|busy [REPORT.json]") unless %w[break busy].include?(ARGV[0])
Drill.new(ARGV[0]).run
