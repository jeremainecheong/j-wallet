# frozen_string_literal: true

module Wallet
  # Adds to a page of wallet movements what explains each one: the order and
  # merchant behind a payment, release or refund, the other buyer in a
  # transfer, the card or bank account behind a payment. A read model, like History: it
  # reads the tables that own each kind of reference by SQL.
  #
  # One statement per kind of thing the page holds, each a lookup by primary
  # key, so a page of transfers never touches the order tables.
  class Explain
    # Journal reference type => the table whose row names the order.
    ORDER_SOURCES = {
      "payments.payment" => Sequel[:payments][:payments],
      "orders.funding_plan" => Sequel[:orders][:funding_plans],
      "payments.refund" => Sequel[:payments][:refunds]
    }.freeze
    MONEY_REQUESTS = Sequel[:wallet][:money_requests]
    ASKS = Sequel[:wallet][:asks]
    SCHEDULE_RUNS = Sequel[:wallet][:schedule_runs]
    ORDERS = Sequel[:orders][:orders]
    MERCHANTS = Sequel[:onboarding][:merchants]
    ACCOUNTS = Sequel[:identity][:buyer_accounts]
    CARDS = Sequel[:identity][:saved_payment_methods]
    TOPUPS = Sequel[:wallet][:topups]
    BANKS = Sequel[:identity][:bank_accounts]
    POTS = Sequel[:wallet][:pots]
    POT_MOVES = Sequel[:wallet][:pot_moves]

    # Money sent to a shop in another cell, and what came back.
    ELSEWHERE = { "placement.crossing" => [Sequel[:placement][:crossings], %i[order_id merchant_name order_reference]],
                  "placement.homecoming" => [Sequel[:placement][:homecomings], %i[order_id merchant_name]] }.freeze

    BANK_KINDS = %w[bank_topup_advance bank_topup bank_topup_return topup_chargeback].freeze

    def initialize(db, wallet)
      @db = db
      @wallet = wallet
    end

    def call(rows)
      rows = rows.map(&:dup)
      add_rewards(rows)
      add_orders(rows)
      add_elsewhere(rows)
      add_counterparties(rows)
      add_cards(rows)
      add_banks(rows)
      add_pots(rows)
      rows
    end

    private

    # What a reward covered of each payment.
    def add_rewards(rows)
      paid = rows.select { |row| row[:reference_type] == "payments.payment" }
      rewards = lookup(ORDER_SOURCES["payments.payment"], paid.map { |row| row[:reference_id] }, :id, :reward_amount)
      paid.each { |row| row[:reward_amount] = rewards[row[:reference_id]] }
    end

    def add_orders(rows)
      ORDER_SOURCES.each do |type, table|
        explained = rows.select { |row| row[:reference_type] == type }
        orders = lookup(table, explained.map { |row| row[:reference_id] }, :id, :order_id)
        explained.each { |row| row[:order_id] = orders[row[:reference_id]] }
      end
      ids = rows.filter_map { |row| row[:order_id] }.uniq
      return if ids.empty?

      orders = @db[ORDERS].left_join(MERCHANTS, id: :merchant_id).where(Sequel[:orders][:id] => ids)
                          .select(Sequel[:orders][:id], :merchant_reference, :name).as_hash(:id)
      rows.each do |row|
        order = orders[row[:order_id]] or next
        row.update(merchant_reference: order[:merchant_reference], merchant_name: order[:name])
      end
    end

    # The order is in the shop's cell, so what a person wants to read was written down here.
    def add_elsewhere(rows)
      ELSEWHERE.each do |type, (table, columns)|
        moved = rows.select { |row| row[:reference_type] == type }
        next if moved.empty?

        known = @db[table].where(id: moved.map { |row| row[:reference_id] }).select(:id, *columns).as_hash(:id)
        moved.each do |row|
          about = known[row[:reference_id]] or next
          row.update(**about.slice(:order_id, :merchant_name), merchant_reference: about[:order_reference])
        end
      end
    end

    def add_counterparties(rows)
      moved = rows.select { |row| row[:reference_type] == Transfer::OPERATION }
      return if moved.empty?

      transfers = transfers(moved.map { |row| row[:reference_id] })
      wallets = transfers.transform_values { |t| ([t[:from_wallet_id], t[:to_wallet_id]] - [@wallet[:id]]).first }
      owners = lookup(WALLETS, wallets.values.compact, :id, :owner_id)
      emails = lookup(ACCOUNTS, owners.values, :buyer_id, :email)
      moved.each do |row|
        owner = owners[wallets[row[:reference_id]]]
        row.update(counterparty_owner_id: owner, counterparty_email: emails[owner],
                   **transfers.fetch(row[:reference_id], {}).slice(:money_request_id, :note, :planned))
      end
    end

    # Each transfer with the money request it paid or the planned payment it was, if any.
    def transfers(ids)
      @db[TRANSFERS.as(:t)].left_join(MONEY_REQUESTS.as(:r), { transfer_id: Sequel[:t][:id] })
                           .left_join(ASKS.as(:a), { id: Sequel[:r][:ask_id] })
                           .left_join(SCHEDULE_RUNS.as(:s), { transfer_id: Sequel[:t][:id] })
                           .where(Sequel[:t][:id] => ids)
                           .select(Sequel[:t][:id], :from_wallet_id, :to_wallet_id, Sequel[:r][:id].as(:money_request_id),
                                   Sequel.function(:coalesce, Sequel[:a][:note], Sequel[:s][:note]).as(:note),
                                   Sequel.~(Sequel[:s][:schedule_id] => nil).as(:planned)).as_hash(:id)
    end

    def add_cards(rows)
      ids = rows.filter_map { |row| row[:stripe_payment_method_id] }.uniq
      return if ids.empty?

      cards = @db[CARDS].where(stripe_payment_method_id: ids).select(:stripe_payment_method_id, :brand, :last4)
                        .as_hash(:stripe_payment_method_id)
      rows.each do |row|
        card = cards[row[:stripe_payment_method_id]] or next
        row.update(card_brand: card[:brand], card_last4: card[:last4])
      end
    end

    def add_banks(rows)
      moved = rows.select { |row| BANK_KINDS.include?(row[:kind]) }
      return if moved.empty?

      banks = @db[TOPUPS].join(BANKS, id: :bank_account_id).where(Sequel[:topups][:id] => moved.map { |row| row[:reference_id] })
                         .select(Sequel[:topups][:id], :bank_name, :last4).as_hash(:id)
      moved.each do |row|
        bank = banks[row[:reference_id]] or next
        row.update(bank_name: bank[:bank_name], bank_last4: bank[:last4])
      end
    end

    def add_pots(rows)
      moved = rows.select { |row| row[:reference_type] == "wallet.pot_move" }
      pots = lookup(POT_MOVES, moved.map { |row| row[:reference_id] }, :id, :pot_id)
      names = lookup(POTS, pots.values, :id, :name)
      moved.each { |row| row[:pot_name] = names[pots[row[:reference_id]]] }
    end

    def lookup(table, ids, key, value)
      ids = ids.compact.uniq
      ids.empty? ? {} : @db[table].where(key => ids).select_hash(key, value)
    end
  end
end
