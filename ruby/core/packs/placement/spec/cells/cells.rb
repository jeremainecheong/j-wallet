# frozen_string_literal: true

# Three cells in one process: CELL_DATABASES names them (test/cells/run.sh up specs).
module CellHelpers
  def self.urls = ENV.fetch("CELL_DATABASES", "").split.to_h { it.split("=", 2) }
  def self.dbs = @dbs ||= urls.transform_values { Jwallet::Shared::Db.connect(it, max_connections: 8) }

  def db = CellHelpers.dbs.fetch(ENV.fetch("CELL"))

  # Runs the block as a process of that cell would.
  def in_cell(name)
    before = ENV.fetch("CELL", nil)
    become(name)
    yield db
  ensure
    become(before)
  end

  def become(name)
    ENV["CELL"] = name
    Jwallet::Shared::Ids.remove_instance_variable(:@here) if Jwallet::Shared::Ids.instance_variable_defined?(:@here)
    Placement::Clusters.others = nil
  end

  def shop_in(cell) = in_cell(cell) { new_merchant(fee_bps: 290) }
  def wallet_in(cell, balance) = in_cell(cell) { new_wallet(balance:) }
  def balance_in(cell, wallet) = in_cell(cell) { balance_of(wallet) }

  # As the core of a cell gets it. A shop that lives elsewhere is looked for there, as callers do.
  def order(cell, shop, amount, key: SecureRandom.uuid)
    in_cell(cell) do |home|
      Placement.write(home, merchant_id: shop) do |there|
        made = Orders.create(there.db, actor: "merchant:#{shop}", key:, merchant_id: shop, intent: "CAPTURE", amount: usd(amount))
        made.fetch("id")
      end
    end
  rescue Placement::WrongCell => e
    order(e.cell, shop, amount, key:)
  end

  def pay(cell, order_id, wallet_id, key: SecureRandom.uuid)
    in_cell(cell) { |home| Placement.pay_with_wallet(home, actor: "buyer", key:, order_id:, wallet_id:) }
  end

  def refund(cell, order_id, shop, amount, key: SecureRandom.uuid)
    in_cell(cell) do |home|
      Placement.refund(home, order_id:) do |there|
        Refunds.create_for_order(there, actor: "merchant:#{shop}", key:, order_id:, amount: usd(amount))
      end
    end
  end

  # What all cells owe each other, by currency. {} is right.
  def owed = Placement::Audit.owed(*CellHelpers.dbs.values)
end

RSpec.configure do |config|
  config.include CellHelpers, :cells
  config.before(:each, :cells) { skip "CELL_DATABASES is not set (test/cells/README.md)" if CellHelpers.urls.empty? }
  config.around(:each, :cells) { |example| CellHelpers.urls.empty? ? example.run : in_cell("a") { example.run } }
end
