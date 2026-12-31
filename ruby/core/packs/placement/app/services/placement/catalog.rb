# frozen_string_literal: true

module Placement
  # What belongs to a shop, table by table. placement_catalog_spec fails when a
  # migration adds a table about a shop that is not named here, so nobody can
  # forget one and find out when a shop has moved without it.
  module Catalog
    # key:     its primary key
    # part:    settings are only changed at home and always flow from there;
    #          sales flow from wherever the shop lives
    # shop:    the column that says whose it is, or {column => parent table}
    # ledger:  rows that are never changed, so a copy is never written twice
    # private: columns that mean something on their own cluster only
    Table = Data.define(:name, :key, :part, :shop, :ledger, :private) do
      def initialize(name:, key:, shop:, part: "sales", ledger: false, private: []) = super
      def to_s = name
    end

    # Parents before children.
    TABLES = [
      { name: "onboarding.merchants", key: %i[id], part: "settings", shop: :id, private: %i[organisation_id lives_here] },
      { name: "onboarding.connected_accounts", key: %i[merchant_id], part: "settings", shop: :merchant_id },
      { name: "onboarding.restrictions", key: %i[id], part: "settings", shop: :merchant_id },
      { name: "rewards.programs", key: %i[id], part: "settings", shop: :merchant_id },
      { name: "ledger.ledger_accounts", key: %i[id], shop: :owner_id, ledger: true },
      { name: "ledger.journals", key: %i[id], shop: :journal, ledger: true },
      { name: "ledger.postings", key: %i[journal_id id], shop: :journal, ledger: true },
      { name: "ledger.balances", key: %i[ledger_account_id], shop: { ledger_account_id: "ledger.ledger_accounts" } },
      { name: "ledger.balance_shards", key: %i[ledger_account_id shard],
        shop: { ledger_account_id: "ledger.ledger_accounts" } },
      { name: "rewards.members", key: %i[id], shop: :merchant_id },
      { name: "orders.orders", key: %i[id], shop: :merchant_id },
      { name: "orders.order_lines", key: %i[order_id position], shop: { order_id: "orders.orders" } },
      { name: "payments.payments", key: %i[id], shop: { order_id: "orders.orders" } },
      { name: "payments.refunds", key: %i[id], shop: { order_id: "orders.orders" } },
      { name: "rewards.visits", key: %i[payment_id], shop: :merchant_id },
      { name: "funds.releases", key: %i[id], shop: :merchant_id },
      { name: "funds.release_items", key: %i[posting_id], shop: { release_id: "funds.releases" } },
      # The shop's own requests, so that a repeated one gets its answer wherever it arrives.
      { name: "integration.idempotency_requests", key: %i[actor operation idem_key], shop: :actor }
    ].map { Table.new(**it) }.freeze

    PARTS = %w[settings sales].freeze

    # Never needed to take a payment or refund one. They are kept at home,
    # some worked out from the copy that is there.
    AT_HOME = %w[
      billing.rate_changes billing.usage_daily billing.usage_rollups customers.campaigns customers.consent_log
      customers.consents customers.customers customers.figures customers.messages customers.shops customers.visits
      funds.payout_schedules
      integration.merchant_webhook_deliveries integration.merchant_webhook_endpoints onboarding.api_keys
      onboarding.capability_requests onboarding.legal_entities onboarding.payout_accounts onboarding.people
      onboarding.staff_settings reports.accounts reports.books reports.emails reports.hours reports.items reports.loads
      reports.shops risk.assessments risk.shop_settings wallet.budgets orders.product_photos orders.invoice_numbers
      features.shops features.changes placement.crossings placement.gates placement.shops placement.copies
      placement.switches placement.arrivals
    ].freeze

    # A shop that has any of these cannot move yet: selling this way needs
    # tables that stay at home. {table => which rows count, or nil for all}
    BLOCKING = {
      "cases.disputes" => nil, "deals.offers" => nil, "deals.sales" => nil, "gifts.cards" => nil, "gifts.shops" => nil,
      "funds.holds" => "status = 'ACTIVE'", "funds.payouts" => "status IN ('PENDING', 'TRANSFERRED')",
      "funds.reserve_policies" => "reserve_bps > 0", "onboarding.locations" => nil, "onboarding.staff" => nil,
      "onboarding.staff_shifts" => nil, "orders.discounts" => nil, "orders.invoice_settings" => nil, "orders.invoices" => nil,
      "orders.payment_links" => nil, "orders.store_orders" => nil, "orders.stores" => nil, "orders.till_closings" => nil,
      "orders.till_items" => nil, "orders.till_registers" => nil, "orders.till_sales" => nil, "orders.till_settings" => nil,
      "prepaid.credits" => nil, "risk.entries" => nil, "risk.reviews" => "status IN ('WAITING', 'OPEN')",
      "subscriptions.charges" => nil, "subscriptions.plans" => nil,
      "subscriptions.subscriptions" => nil, "subscriptions.uses" => nil,
      "tax.rates" => nil
    }.freeze

    module_function

    def [](name) = TABLES.find { it.name == name }
    def part(name) = TABLES.select { it.part == name }

    # The value a shop's rows have in the column `shop` names.
    def value(table, merchant_id) = table.shop == :actor ? "merchant:#{merchant_id}" : merchant_id

    # The columns to copy, sorted, so both clusters write a row the same way.
    def columns(db, table)
      @columns ||= {}
      @columns[table.name] ||= begin
        schema, name = table.name.split(".")
        db[Sequel[:information_schema][:columns]]
          .where(table_schema: schema, table_name: name, is_hidden: "NO", is_generated: "NEVER")
          .order(:column_name).select_map(:column_name).map(&:to_sym) - table.private
      end
    end
  end
end
