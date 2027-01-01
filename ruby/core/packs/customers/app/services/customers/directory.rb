# frozen_string_literal: true

module Customers
  # Reads for the shop's customer pages. Contacts are filled in only for
  # customers who share them.
  class Directory
    SORTS = { "RECENT" => :last_visit_at, "SPENT" => :spent, "VISITS" => :visits }.freeze
    MAX_PAGE = 100
    # Names are encrypted, so a search reads the contacts it looks through.
    MAX_SEARCHED = 5_000

    # contacts: whether the reader may see who the customers are.
    def initialize(db, merchant_id, contacts: true)
      @db = db
      @contacts = contacts
      @merchant = Merchants.find!(db, merchant_id)
      @merchant_id = @merchant[:id]
      @lapsed_days = Customers.lapsed_days(db, @merchant_id)
    end

    # {people:, has_more:, lapsed_days:} and Figures.
    # group narrows to one of Groups::ALL; query finds a code, and a name or
    # email of those who share theirs.
    def page(group: nil, query: nil, sort: nil, limit: 25, offset: 0)
      raise InvalidRequest, "group must be one of #{Groups::ALL.join(', ')}" unless group.nil? || Groups::ALL.include?(group)
      raise InvalidRequest, "limit must be between 1 and #{MAX_PAGE}" unless limit.between?(1, MAX_PAGE)
      raise InvalidRequest, "offset must be between 0 and 100000" unless offset.between?(0, 100_000)

      column = SORTS.fetch(sort || "RECENT") { raise InvalidRequest, "sort must be one of #{SORTS.keys.join(', ')}" }
      found = narrowed(group, query)
      rows = found.reverse(column, :id).limit(limit + 1, offset).all
      { people: with_contacts(rows.first(limit)), has_more: rows.size > limit, lapsed_days: @lapsed_days,
        **Figures.new(@db, @merchant, @lapsed_days).call }
    end

    def counts = Figures.counts(@db, @merchant_id, @lapsed_days)

    def person(customer_id)
      row = people.where(id: row!(customer_id)[:id]).first or raise NotFound, "customer #{customer_id} not found"
      own = { merchant_id: @merchant_id, buyer_id: row[:buyer_id] }
      { person: with_contacts([row]).first, lapsed_days: @lapsed_days,
        visits: visits(own),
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

      scope.where(id: matching(query))
    end

    # Found first, by code and by person, so that nobody else's row is read.
    def matching(query)
      own = @db[PEOPLE].where(merchant_id: @merchant_id)
      buyers = matching_contacts(query)
      own.where(code: query.upcase).select_map(:id) | (buyers.empty? ? [] : own.where(buyer_id: buyers).select_map(:id))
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

    # The latest, each with what was bought, its price, how much of that had been paid ahead and how much was refunded.
    def visits(own)
      rows = @db[VISITS].where(own).reverse(:at).limit(50).all
      order_ids = rows.map { it[:order_id] }
      orders = @db[Orders::TABLE].where(id: order_ids).select_hash(:id, %i[merchant_reference amount prepaid_amount])
      refunds = Payments.taken_and_refunded(@db, order_ids)
      rows.map do |row|
        reference, price, prepaid = orders[row[:order_id]]
        row.merge(reference: reference.to_s, price: price || row[:paid], prepaid: prepaid.to_i,
                  refunded: refunds.dig(row[:order_id], :refunded_minor).to_i)
      end
    end

    def messages(own)
      followed = @db[VISITS].where(message_id: Sequel[:m][:id], kept: true).exists.as(:followed)
      @db[MESSAGES.as(:m)].join(CAMPAIGNS.as(:g), { id: Sequel[:m][:campaign_id] })
                          .where(own.slice(:merchant_id, :buyer_id).transform_keys { Sequel[:m][it] })
                          .reverse(Sequel[:m][:sent_at]).limit(50)
                          .select(*%i[id sent_at].map { Sequel[:m][it] }, *%i[title body kind].map { Sequel[:g][it] },
                                  followed).all
    end
  end
end
