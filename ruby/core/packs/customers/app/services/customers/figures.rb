# frozen_string_literal: true

require "json"

module Customers
  # The figures above a shop's list of customers: how many there are in each
  # group, how many came this month and each week, and whether newcomers return.
  #
  # They take a look at every customer. For a shop with MANY of them they are
  # kept, and made again by whoever asks once they are FRESH seconds old; the
  # others see the last ones meanwhile. The list itself is always as it is now.
  class Figures
    MANY = 5_000
    FRESH = 60
    # Whoever makes them may fail, and then somebody else has a turn.
    TURN = 20
    WAIT = 4
    KEPT = Sequel[:customers][:figures]
    WEEKS = 12

    # By number, counted from the first. Each customer's visits of a week are put together before
    # anything else is done with them, because a busy shop has several times as many visits as customers.
    WEEKS_SQL = <<~SQL
      SELECT week, count(*) AS customers, count(*) FILTER (WHERE c.first_visit_at < v.last) AS returning
        FROM (SELECT buyer_id, floor((extract(epoch FROM at) - extract(epoch FROM :since::TIMESTAMPTZ)) / 604800)::INT8 AS week,
                     max(at) AS last
                FROM customers.visits WHERE merchant_id = :merchant_id AND at >= :since AND kept GROUP BY 1, 2) AS v
        JOIN customers.customers c ON c.merchant_id = :merchant_id AND c.buyer_id = v.buyer_id
       GROUP BY 1
    SQL

    MONTH_SQL = <<~SQL
      SELECT count(DISTINCT buyer_id) FROM customers.visits WHERE merchant_id = :merchant_id AND at > now() - INTERVAL '30 days' AND kept
    SQL

    # Of each group, how many there are, may be written to, and can be now.
    def self.counts(db, merchant_id, lapsed_days)
      yes = ->(column) { Sequel.function(:count).*.filter(column) }
      rows = Groups.people(db, merchant_id, lapsed_days).group(:group)
                   .select(:group, Sequel.function(:count).*.as(:count), yes[:messages].as(:agreed),
                           yes[:reachable].as(:reachable)).as_hash(:group)
      Groups::ALL.to_h { |name| [name, rows.fetch(name, { count: 0, agreed: 0, reachable: 0 }).except(:group)] }
    end

    def self.forget(db, merchant_id) = db[KEPT].where(merchant_id:).delete

    def initialize(db, merchant, lapsed_days)
      @db = db
      @merchant = merchant
      @merchant_id = merchant[:id]
      @lapsed_days = lapsed_days
    end

    # {groups: {name => {count:, agreed:, reachable:}}, total:, month:, weeks:, newcomers:}
    def call
      last = kept
      return many? ? first_time(begin_them) : make unless last
      return first_time(my_turn?) unless last[:figures]

      last[:fresh] || !my_turn? ? read(last[:figures]) : make_and_keep
    end

    private

    # Nobody can see the last ones when there are none, so the others wait for whoever was first.
    def first_time(mine)
      found = await unless mine
      found ? read(found) : make_and_keep
    end

    def make_and_keep = make.tap { keep(it) }

    def kept
      @db[KEPT].where(merchant_id: @merchant_id)
               .select(:figures, Sequel.lit("made_at > now() - INTERVAL '#{FRESH} seconds'").as(:fresh)).first
    end

    def many? = !@db[PEOPLE].where(merchant_id: @merchant_id).limit(1, MANY - 1).get(:id).nil?

    def begin_them = @db[KEPT].insert_conflict.returning(:merchant_id).insert(merchant_id: @merchant_id).any?

    def my_turn?
      @db[KEPT].where(merchant_id: @merchant_id).where(Sequel.lit("turn_at < now() - INTERVAL '#{TURN} seconds'"))
               .update(turn_at: Sequel::CURRENT_TIMESTAMP) == 1
    end

    # Longer than it takes for half a million customers, and less than a reader's patience.
    def await
      (WAIT * 10).times do
        sleep(0.1)
        figures = kept&.fetch(:figures)
        return figures if figures
      end
      nil
    end

    def make
      groups = Figures.counts(@db, @merchant_id, @lapsed_days)
      { groups:, total: groups.each_value.sum { it[:count] }, weeks:, newcomers: Newcomers.new(@db, @merchant).call,
        month: @db.fetch(MONTH_SQL, merchant_id: @merchant_id).get }
    end

    def keep(made)
      row = { figures: made.to_json, made_at: Sequel::CURRENT_TIMESTAMP, turn_at: Sequel::CURRENT_TIMESTAMP }
      @db[KEPT].insert_conflict(target: :merchant_id, update: row).insert(merchant_id: @merchant_id, **row)
    end

    def read(figures)
      found = JSON.parse(figures, symbolize_names: true)
      [found[:weeks], found[:newcomers][:months]].each { |rows| rows.each { it[:starts_on] = Date.iso8601(it[:starts_on]) } }
      found[:newcomers][:reminder_after_days] = Newcomers.new(@db, @merchant).reminder_after_days
      found.merge(groups: found[:groups].transform_keys(&:to_s))
    end

    def weeks
      today = Time.now.utc.to_date
      first = today - (today.cwday - 1) - (7 * (WEEKS - 1))
      found = @db.fetch(WEEKS_SQL, merchant_id: @merchant_id,
                                   since: Time.utc(first.year, first.month, first.day)).as_hash(:week)
      Array.new(WEEKS) do |i|
        found.fetch(i, { customers: 0, returning: 0 }).except(:week).merge(starts_on: first + (7 * i))
      end
    end
  end
end
