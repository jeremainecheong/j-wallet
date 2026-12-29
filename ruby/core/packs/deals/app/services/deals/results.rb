# frozen_string_literal: true

module Deals
  # How deals are doing: how many were sold and not taken back, what customers
  # paid for them, and what is still to be spent.
  module Results
    NONE = { sold: 0, taken: 0, unspent: 0 }.freeze

    module_function

    # {offer id => {sold:, taken:, unspent:}}
    def call(db, ids)
      found = db[SALES.as(:s)].join(Prepaid::TABLE.as(:p), id: Sequel[:s][:credit_id])
                              .where(Sequel[:s][:offer_id] => ids).exclude(Sequel[:p][:status] => %w[WAITING CANCELLED])
                              .group(Sequel[:s][:offer_id])
                              .select(Sequel[:s][:offer_id], Sequel.function(:count).*.as(:sold),
                                      Sequel.function(:sum, Sequel[:p][:paid]).as(:taken),
                                      Sequel.function(:sum, Sequel[:p][:balance]).as(:unspent)).as_hash(:offer_id)
      ids.to_h { |id| [id, NONE.to_h { |name, _| [name, found.dig(id, name).to_i] }] }
    end
  end
end
