# frozen_string_literal: true

module Rewards
  # Where a buyer stands: their stamps and credit at a shop, with its terms.
  # {"merchant_id", "merchant_name", "program", "stamps", "credit", "currency", "visits", "expires_at"}
  module Standings
    LIMIT = 50

    module_function

    # Shops with something to spend, or a program still running.
    def of_buyer(db, buyer_id)
      raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(buyer_id)

      rows = db[MEMBERS].join(Merchants::TABLE, { id: :merchant_id }, table_alias: :m)
                        .where(buyer_id:).exclude(visits: 0)
                        .where(Sequel.lit("members.credit > 0 OR m.rewards_program_id IS NOT NULL"))
                        .reverse(:last_visit_at).limit(LIMIT)
                        .select_all(:members).select_append(Sequel[:m][:name], Sequel[:m][:rewards_program_id]).all
      rows.map { |row| to_h(db, row, row) }
    end

    def waiting(db, merchant_id, buyer_ids)
      program = Programs.active(db, Merchants.find!(db, merchant_id))
      card = { needed: Programs.stamps_needed(program), reward: program[:reward_amount] } if program&.fetch(:kind) == "STAMPS"
      rows = db[MEMBERS].where(merchant_id:, buyer_id: buyer_ids).where(Sequel.lit("credit > 0 OR stamps > 0"))
                        .where(Sequel.lit("expires_at IS NULL OR expires_at > now()")).order(:credit).all
      # Somebody with rewards in two currencies hears of the larger one.
      rows.filter_map do |row|
        counts = card && row[:currency] == program[:currency]
        next unless row[:credit].positive? || counts

        [row[:buyer_id], { credit: Members.backing(row[:credit]), currency: row[:currency], expires_at: row[:expires_at]&.iso8601,
                           stamps: counts ? row[:stamps] : 0, **(counts ? card : {}) }]
      end.to_h
    end

    # nil unless the shop's rewards apply to the order's currency or the buyer
    # has credit left.
    def for_order(db, order, buyer_id)
      return if order[:prepaid_kind]

      merchant = Merchants.find!(db, order[:merchant_id])
      program = Programs.active(db, merchant)
      running = !program.nil? && program[:currency] == order[:currency]
      member = member_of(db, order, buyer_id)
      return unless running || member[:credit].positive?

      shop = merchant.merge(rewards_program_id: running ? program[:id] : nil)
      payable = order[:intent] == "CAPTURE" && order[:status] == "CREATED"
      { **to_h(db, member, shop), "usable" => payable ? [member[:credit], Orders.due(order)].min.clamp(0..) : 0 }
    end

    # An open link has no price yet, so all of the credit counts as usable.
    def for_link(db, link, buyer_id)
      amount = link[:amount] || PaymentLinks::MAX_CHOSEN_AMOUNT
      for_purchase(db, { **link.slice(:merchant_id, :currency), amount: }, buyer_id)
    end

    # purchase is {merchant_id:, currency:, amount:}.
    def for_purchase(db, purchase, buyer_id)
      for_order(db, { prepaid_amount: 0, **purchase, intent: "CAPTURE", status: "CREATED" }, buyer_id)
    end

    def by_order(db, order_ids)
      return {} if order_ids.empty?

      rows = paid(db, order_ids).join(VISITS.as(:v), { payment_id: :id })
                                .select(Sequel[:pay][:order_id], Sequel[:v][:used], Sequel[:v][:earned],
                                        Sequel[:v][:stamps]).all
      rows.to_h { [it[:order_id], it.slice(:used, :earned, :stamps)] }
    end

    # {"kind", "stamps_earned", "earned", "used"} of the order, {"stamps", "credit", "ready"} as they are now.
    def after_order(db, order_id)
      row = paid(db, order_id).join(VISITS.as(:v), { payment_id: :id })
                              .join(MEMBERS.as(:m), { id: Sequel[:v][:member_id] })
                              .join(PROGRAMS.as(:p), { id: Sequel[:v][:program_id] })
                              .select(Sequel[:p][:kind], Sequel[:v][:stamps].as(:stamps_earned), Sequel[:v][:earned],
                                      Sequel[:v][:used], Sequel[:m][:stamps], Sequel[:m][:credit]).first or return
      credit = Members.backing(row[:credit])
      { **row.transform_keys(&:to_s), "credit" => credit, "ready" => credit.positive? }
    end

    # The same for the buyer who paid, with the shop's name and terms.
    def after_order_of(db, order_id, buyer_id)
      visit = db[VISITS].join(MEMBERS.as(:m), { id: Sequel[:visits][:member_id] })
                        .where(Sequel[:visits][:payment_id] => paid(db, order_id).select(:id), Sequel[:m][:buyer_id] => buyer_id)
                        .exclude(program_id: nil)
                        .select(Sequel[:visits][:program_id], Sequel[:visits][:merchant_id]).first or return
      shop = Merchants.find!(db, visit[:merchant_id])
      after_order(db, order_id).merge("program" => Programs.find(db, visit[:program_id]), "merchant_name" => shop[:name])
    end

    # Payments by order. The status is what lets the database use its index.
    def paid(db, order_id)
      db[PAYMENTS].where(order_id:, status: "SUCCEEDED").from_self(alias: :pay)
    end

    def member_of(db, order, buyer_id)
      found = db[MEMBERS].where(merchant_id: order[:merchant_id], buyer_id:, currency: order[:currency]).first if
        Jwallet::Shared::Ids.uuid?(buyer_id.to_s)
      found || { merchant_id: order[:merchant_id], currency: order[:currency], stamps: 0, credit: 0, visits: 0 }
    end

    def to_h(db, member, merchant)
      program = Programs.active(db, merchant)
      { "merchant_id" => member[:merchant_id], "merchant_name" => merchant[:name], "program" => program,
        "stamps" => member[:stamps], "credit" => Members.backing(member[:credit]), "currency" => member[:currency],
        "visits" => member[:visits], "expires_at" => member[:expires_at] }
    end
    private_class_method :paid, :member_of, :to_h
  end
end
