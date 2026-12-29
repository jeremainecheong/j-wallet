# frozen_string_literal: true

module Customers
  # The groups a shop's customers fall into, one each:
  #
  #   LAPSED      not in for lapsed_days, which the shop sets
  #   NEW         one visit so far
  #   REGULAR     at least four, on average no further apart than lapsed_days
  #   OCCASIONAL  everybody else
  module Groups
    ALL = %w[REGULAR NEW OCCASIONAL LAPSED].freeze
    REGULAR_VISITS = 4

    module_function

    # The group as SQL, of a row of customers.customers called c.
    def sql(lapsed_days)
      gap = "#{Integer(lapsed_days)} * INTERVAL '1 day'"
      Sequel.lit(<<~SQL.squeeze(" "))
        CASE WHEN c.last_visit_at < now() - #{gap} THEN 'LAPSED'
             WHEN c.visits = 1 THEN 'NEW'
             WHEN c.visits >= #{REGULAR_VISITS} AND c.last_visit_at - c.first_visit_at <= (c.visits - 1) * #{gap} THEN 'REGULAR'
             ELSE 'OCCASIONAL' END
      SQL
    end

    # A shop's customers with their group and what they agreed to. "reachable"
    # is agreed to messages and not written to in the last week.
    def people(db, merchant_id, lapsed_days)
      db[PEOPLE.as(:c)].left_join(CONSENTS.as(:k), { merchant_id: Sequel[:c][:merchant_id], buyer_id: Sequel[:c][:buyer_id] })
                       .where(Sequel[:c][:merchant_id] => merchant_id).exclude(Sequel[:c][:visits] => 0)
                       .select_all(:c)
                       .select_append(sql(lapsed_days).as(:group), coalesce(:shared), coalesce(:messages),
                                      REACHABLE.as(:reachable))
                       .from_self(alias: :people)
    end

    REACHABLE = Sequel.lit("COALESCE(k.messages AND (k.last_message_at IS NULL OR " \
                           "k.last_message_at < now() - INTERVAL '#{REST_DAYS} days'), false)")

    def coalesce(column) = Sequel.function(:coalesce, Sequel[:k][column], false).as(column)
    private_class_method :coalesce
  end
end
