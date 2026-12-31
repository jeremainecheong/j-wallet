# frozen_string_literal: true

module Jwallet
  module Demo
    # Empties the database for a fresh world. Everything goes except what
    # migrations and seeds put there: the platform's own ledger accounts,
    # which start again from zero, and the outbox, which only ever grows
    # because Kafka's changefeed reads it. Core keeps the price list in memory,
    # so its rows stay too. The names of earlier sealed records stay, so that
    # someone who looked before is told why there is a new one.
    class Wipe
      SCHEMAS = Backdate::SCHEMAS + %w[features ops recon reports status help_desk personal_data ledger_log]
      KEPT = %w[integration.outbox billing.plans ledger.ledger_accounts ledger.balances ledger_log.logs].freeze

      def initialize(admin)
        @admin = admin
      end

      def call
        found = @admin[Sequel[:information_schema][:tables]].where(table_schema: SCHEMAS, table_type: "BASE TABLE")
        tables = found.select_map(%i[table_schema table_name]).map { |table| table.join(".") } - KEPT
        @admin.run("TRUNCATE #{tables.join(', ')} CASCADE")
        @admin.run("DELETE FROM ledger.balances WHERE ledger_account_id IN " \
                   "(SELECT id FROM ledger.ledger_accounts WHERE owner_type != 'platform')")
        @admin.run("DELETE FROM ledger.ledger_accounts WHERE owner_type != 'platform'")
        @admin.run("UPDATE ledger.balances SET amount = 0, version = 0")
      end
    end
  end
end
