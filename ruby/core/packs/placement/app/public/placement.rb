# frozen_string_literal: true

# Which cluster a shop lives on. Everybody starts in the home cluster, and
# most stay there. A shop can be moved to another, separate CockroachDB
# cluster while it takes payments, and back.
#
# The rule everything rests on: a shop's money is only ever changed on the
# cluster whose onboarding.merchants row says lives_here, and at most one
# says so. The use cases check it in their own transaction
# (Merchants::Elsewhere). What this module adds is only convenience on top:
# it finds the right cluster, and waits out the moment in which neither
# takes payments. A wrong guess here costs a try, never money.
#
# With no second cluster configured every method goes straight home.
module Placement
  # The platform account that stands for everybody on the other side.
  OTHER = "other_cluster"

  # Between two clusters for longer than a request may wait.
  class Moving < StandardError
    def initialize = super("this shop is moving, retry with the same idempotency key")
  end

  class InvalidRequest < StandardError; end

  # What was asked for is kept in another cell, and only there.
  class WrongCell < StandardError
    attr_reader :cell

    def initialize(cell)
      @cell = cell
      super("this belongs to cell #{cell}")
    end
  end

  # A cell's database does not answer: Sequel::DatabaseDisconnectError, and safe to repeat.
  Unreachable = Reach::Unreachable

  # Another mover took over the shop meanwhile. This one starts again from
  # what the databases say.
  class Overtaken < StandardError; end

  module_function

  # Runs the block with the cluster the order's, payment's or merchant's shop
  # lives on. The block changes something, and raises Merchants::Elsewhere
  # when it was the wrong one.
  def write(home, **id, &) = Route.new(home, **id).write(&)

  # The same for a block that only reads.
  def read(home, **id, &) = Route.new(home, **id).read(&)

  # Payments.pay_with_wallet, wherever the shop lives.
  def pay_with_wallet(home, order_id:, **request, &)
    return Payments.pay_with_wallet(home, order_id:, **request, &) if Clusters.alone?

    Crossing.resume(home, **request.slice(:actor, :key))
    write(home, order_id:) do |cluster|
      next Payments.pay_with_wallet(home, order_id:, **request, &) if cluster.home?

      Crossing.start(home, cluster, order_id:, **request)
    end
  end

  # Runs a refund where the shop lives, and brings what it gave a wallet home.
  def refund(home, **id)
    write(home, **id) do |cluster|
      result = yield(cluster.db)
      Homecoming.new(home, cluster).after_refund(**id) unless Clusters.alone?
      result
    end
  end

  # Finishes what a stopped process left halfway: payments sent across and
  # refunds on their way home. Returns how many. Run by bin/mover.
  def sweep(home, older_than: 30)
    return 0 if Clusters.alone?

    # Each cell has a mover of its own, which looks after the visitors there.
    clusters = Clusters.cells? ? [Clusters.own(home)] : Clusters.others
    brought, = Clusters.ask(clusters) { Homecoming.new(home, it).call }
    brought.sum + Crossing.settle_old(home, older_than:)
  end

  # Daily work that goes through every shop, on each cluster in turn: yields its
  # database. A cluster only touches the shops that live on it. Cells each do their own.
  def each_other(&) = Clusters.cells? ? [] : Clusters.others.map(&:db).each(&)

  # Runs the block as one of the requests that callers wait for. Only a few of them at a time may have to do
  # with the same other cell, so that a slow one does not keep everybody waiting here (Reach).
  def request(&) = Reach.request(&)

  # Raises WrongCell when a wallet lives in another cell and only visits this one.
  # Its balance here says nothing.
  def check_wallet!(home, wallet_id)
    return if Clusters.alone?

    made = Clusters.made(home, wallet_id)
    # Only ids from before there were cells do not say.
    elsewhere = made ? (made.name unless made.home?) : Visitors.lives_on(home, wallet_id)
    raise WrongCell, elsewhere if elsewhere
  end

  # Raises WrongCell when a shop's settings are kept in another cell.
  def check_shop!(home, merchant_id)
    made = Clusters.made(home, merchant_id)
    raise WrongCell, made.name if made && !made.home?
  end

  # Moves shops off this cell while it is too busy, and back when there is room.
  # For bin/mover, one for each cell. busy: called for how busy its database is, 0 to 1.
  def keeper(home, busy:, **) = Keeper.new(home, busy:, **)

  # Asks for a shop to live on the named cluster. bin/mover does the work.
  # Raises InvalidRequest with everything that stands in the way.
  def move(home, merchant_id:, to:) = Plan.new(home, merchant_id).move(to)

  # Someone to look after one shop's move, for bin/mover and the drills.
  def caretaker(home, merchant_id, cluster:, **) = Caretaker.new(home, merchant_id, cluster, **)

  # Compares every row of a shop on both clusters and what the clusters owe
  # each other. For when nothing is under way. Returns what is wrong: {} is good.
  def differences(home, merchant_id)
    cluster = home[Plan::SHOPS].where(merchant_id:).get(:cluster)
    away = cluster ? Clusters.named(home, cluster) : Clusters.others.first
    { rows: Catalog::PARTS.reduce({}) { |all, part| all.merge(Audit.differences(home, away.db, merchant_id, part:)) },
      owed: Audit.owed(*Clusters.all(home).map(&:db)) }.reject { |_, found| found.empty? }
  end

  # [{merchant_id:, wanted:, cluster:, lives_on:}] for the shops being looked after.
  def status(home) = Plan.all(home)

  # The same without asking the clusters where each one lives.
  def wanted(home) = Plan.wanted(home)
end
