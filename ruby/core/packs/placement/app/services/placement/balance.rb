# frozen_string_literal: true

module Placement
  # Decides which shop leaves a busy cell, and for where. Only arithmetic, so
  # that specs can try thousands of days in a second.
  #
  # The rule is the weighted move of Google's Slicer (Adya and others, OSDI
  # 2016): of all moves take the one that evens things out most for what it
  # costs, here in rows to copy. Slicer moves ranges of keys and we move
  # shops, so one shop is never split.
  module Balance
    Cell = Data.define(:name, :busy)
    # busy: the shop's part of its cell's work. rows: about how many to copy.
    Shop = Data.define(:id, :busy, :rows)
    Move = Data.define(:shop, :to, :relief)

    # A cell works hard above this, and answers begin to take longer.
    HOT = 0.70
    # No cell is filled beyond this by a move. The gap to HOT is what keeps a
    # shop from being sent on by the cell it was just sent to.
    ROOM = 0.55
    # A shop goes home when home would not be busier than this with it.
    CALM = 0.40
    # The part of a shop's work that goes with it. The rest is money leaving the wallets of its
    # customers here, and that stays. Measured with customers from all cells: about two thirds go.
    GOES = 0.7
    # A move that makes less difference than this is not worth making.
    WORTH = 0.04
    # What every move costs, however small the shop, in rows.
    START = 5_000
    # Shops sent away before looking again what came of it. A guess of how busy a
    # shop makes its cell is not good enough for more.
    AT_ONCE = 3

    module_function

    # The moves to make now: the best one, then the best after that, until the cell has room itself.
    # Asks the block about each, which may refuse. [] when the cell is not too busy.
    def plan(own, others, shops, &)
      return [] unless own.busy > HOT

      AT_ONCE.times.each_with_object([]) do |_, moves|
        break moves if own.busy <= ROOM

        move = choices(own, others, shops).find(&) or break moves
        moves << move
        shops = shops.reject { it.id == move.shop.id }
        own = own.with(busy: own.busy - (move.shop.busy * GOES))
        others = others.map { it.name == move.to ? it.with(busy: it.busy + move.shop.busy) : it }
      end
    end

    # All moves worth making, the best first.
    #
    # Taking the shop that is most of the load to another cell would only move
    # the trouble. The larger of the two loads counts, so then its small
    # neighbours leave and the big one gets the cell for itself.
    def choices(own, others, shops)
      moves = shops.product(others).filter_map do |shop, to|
        arrives = to.busy + shop.busy
        relief = own.busy - [own.busy - (shop.busy * GOES), arrives].max
        Move.new(shop:, to: to.name, relief:) if arrives <= ROOM && relief >= WORTH
      end
      moves.sort_by { |move| -move.relief / (START + move.shop.rows) }
    end

    # Whether a shop the balancer sent away can come home.
    def home?(own, shop) = own.busy + shop.busy <= CALM
  end
end
