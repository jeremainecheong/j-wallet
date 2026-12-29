# frozen_string_literal: true

module Prepaid
  # An order's credits from the moment its payment starts. Each method locks
  # them first, by id, so two orders sharing credits queue instead of crossing.
  class Spending
    def initialize(db, order_id)
      Jwallet::Shared::Db.require_transaction!(db)
      @db = db
      @order_id = order_id
    end

    # Raises Gone when a credit no longer covers its share.
    def hold!
      each("PLANNED") do |use, credit|
        raise Gone, "credit #{credit[:id]} no longer covers #{use[:amount]}" unless
          credit[:status] == "ACTIVE" && credit[:balance] >= use[:amount]

        move(credit, balance: -use[:amount], held: use[:amount])
      end
      mark("PLANNED", "HELD")
    end

    def release!
      each("HELD") do |use, credit|
        move(credit, balance: use[:amount], held: -use[:amount])
        empty(credit, use[:amount])
      end
      mark("HELD", "PLANNED")
    end

    # Returns whose money it was, if anyone's.
    def spend!
      owners = []
      each("HELD") do |use, credit|
        move(credit, held: -use[:amount])
        owners << credit[:owner_id]
      end
      mark("HELD", "SPENT")
      owners.compact.first
    end

    # Last used, first returned.
    def give_back!(amount)
      each("SPENT") do |use, credit|
        share = [amount, use[:amount] - use[:returned]].min
        next unless share.positive?

        amount -= share
        @db[USES].where(order_id: @order_id, credit_id: credit[:id]).update(returned: Sequel[:returned] + share)
        move(credit, balance: share)
        empty(credit, share)
      end
      raise InvalidRequest, "order #{@order_id} has less prepaid money to return" unless amount.zero?
    end

    private

    def each(status)
      uses = @db[USES].where(order_id: @order_id, status:).reverse(:position).all
      credits = @db[CREDITS].where(id: uses.map { it[:credit_id] }).order(:id).for_update.all.to_h { [it[:id], it] }
      uses.each { |use| yield use, credits.fetch(use[:credit_id]) }
    end

    def move(credit, **changes)
      @db[CREDITS].where(id: credit[:id]).update(changes.to_h { |column, by| [column, Sequel[column] + by] })
    end

    def mark(from, to) = @db[USES].where(order_id: @order_id, status: from).update(status: to)

    # Money that comes back to a credit whose own payment was charged back is the shop's.
    def empty(credit, amount)
      Sale.cancel!(@db, credit, amount, reference_type: "orders.order", reference_id: @order_id) if credit[:status] == "CANCELLED"
    end
  end
end
