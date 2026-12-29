# frozen_string_literal: true

module Customers
  # Reads for the shop's customer pages. Contacts are filled in only for
  # customers who share them.
  class Directory
    SORTS = { "RECENT" => :last_visit_at, "SPENT" => :spent, "VISITS" => :visits }.freeze
    MAX_PAGE = 100
    # Names are encrypted, so a search reads the contacts it looks through.
    MAX_SEARCHED = 5_000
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

    # contacts: whether the reader may see who the customers are.
    def initialize(db, merchant_id, contacts: true)
      @db = db
      @contacts = contacts
      @merchant_id = Merchants.find!(db, merchant_id)[:id]
      @lapsed_days = Customers.lapsed_days(db, @merchant_id)
    end

    # {people:, has_more:, total:, lapsed_days:, groups: {name => {count:, agreed:, reachable:}}, month:, weeks:}.
    # group narrows to one of Groups::ALL; query finds a code, and a name or
    # email of those who share theirs.
    def page(group: nil, query: nil, sort: nil, limit: 25, offset: 0)
      raise InvalidRequest, "group must be one of #{Groups::ALL.join(', ')}" unless group.nil? || Groups::ALL.include?(group)
      raise InvalidRequest, "limit must be between 1 and #{MAX_PAGE}" unless limit.between?(1, MAX_PAGE)
      raise InvalidRequest, "offset must be between 0 and 100000" unless offset.between?(0, 100_000)

      column = SORTS.fetch(sort || "RECENT") { raise InvalidRequest, "sort must be one of #{SORTS.keys.join(', ')}" }
      found = narrowed(group, query)
      rows = found.reverse(column, :id).limit(limit + 1, offset).all
      groups = counts
      { people: with_contacts(rows.first(limit)), has_more: rows.size > limit, total: groups.each_value.sum { it[:count] },
        groups:, lapsed_days: @lapsed_days, month: @db.fetch(MONTH_SQL, merchant_id: @merchant_id).get, weeks: }
    end

    # Of each group, how many there are, may be written to, and can be now.
    def counts
      yes = ->(column) { Sequel.function(:count).*.filter(column) }
      rows = people.group(:group).select(:group, Sequel.function(:count).*.as(:count), yes[:messages].as(:agreed),
                                         yes[:reachable].as(:reachable)).as_hash(:group)
      Groups::ALL.to_h { |name| [name, rows.fetch(name, { count: 0, agreed: 0, reachable: 0 }).except(:group)] }
    end

    def person(customer_id)
      row = people.where(id: row!(customer_id)[:id]).first or raise NotFound, "customer #{customer_id} not found"
      own = { merchant_id: @merchant_id, buyer_id: row[:buyer_id] }
      { person: with_contacts([row]).first, lapsed_days: @lapsed_days,
        visits: @db[VISITS].where(own).reverse(:at).limit(50).all,
        notes: @db[NOTES].where(customer_id: row[:id]).reverse(:created_at).limit(100).all,
        messages: messages(own) }
    end

    # The bare row. Another shop's customer is reported as missing.
    def row!(customer_id)
      row = @db[PEOPLE].where(merchant_id: @merchant_id, id: customer_id).first if Jwallet::Shared::Ids.uuid?(customer_id)
      row or raise NotFound, "customer #{customer_id} not found"
    end

    def people = Groups.people(@db, @merchant_id, @lapsed_days)

    private

    def narrowed(group, query)
      scope = people
      scope = scope.where(group:) if group
      query = query.to_s.strip.downcase
      return scope if query.empty?

      scope.where(Sequel.expr(code: query.upcase) | Sequel.expr(buyer_id: matching_contacts(query)))
    end

    def matching_contacts(query)
      sharing = @db[CONSENTS].where(merchant_id: @merchant_id, shared: true).limit(MAX_SEARCHED).select_map(:buyer_id)
      contacts(sharing).select { |_, contact| contact.values.any? { it.to_s.downcase.include?(query) } }.keys
    end

    def with_contacts(rows)
      known = contacts(rows.select { it[:shared] }.map { it[:buyer_id] })
      rows.map { |row| row.merge(known.fetch(row[:buyer_id], { name: nil, email: nil })) }
    end

    # Buyer id => {name:, email:}. Only ever called with buyers who share theirs.
    def contacts(buyer_ids)
      return {} if buyer_ids.empty? || !@contacts

      names = Identity.first_names(@db, buyer_ids)
      @db[BuyerAccounts::ACCOUNTS].where(buyer_id: buyer_ids).select_hash(:buyer_id, :email)
                                  .to_h { |id, email| [id, { name: names[id], email: }] }
    end

    def messages(own)
      followed = @db[VISITS].where(message_id: Sequel[:m][:id], kept: true).exists.as(:followed)
      @db[MESSAGES.as(:m)].join(CAMPAIGNS.as(:g), { id: Sequel[:m][:campaign_id] })
                          .where(own.slice(:merchant_id, :buyer_id).transform_keys { Sequel[:m][it] })
                          .reverse(Sequel[:m][:sent_at]).limit(50)
                          .select(*%i[id sent_at].map { Sequel[:m][it] }, *%i[title body kind].map { Sequel[:g][it] },
                                  followed).all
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
