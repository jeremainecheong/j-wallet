# frozen_string_literal: true

module Jwallet
  module Demo
    # Empties the database for a fresh world. Everything goes except what
    # migrations and seeds put there: the platform's own ledger accounts,
    # which start again from zero, and the outbox, which only ever grows
    # because Kafka's changefeed reads it. Core keeps the price list in memory,
    # so its rows stay too. The names of earlier sealed records stay, so that
    # someone who looked before is told why there is a new one.
    #
    # A changefeed ends when its table is truncated, and nobody would start
    # it again: such tables lose their rows instead.
    class Wipe
      SCHEMAS = Backdate::SCHEMAS + %w[features ops recon reports status help_desk personal_data ledger_log]
      KEPT = %w[integration.outbox billing.plans ledger.ledger_accounts ledger.balances ledger_log.logs].freeze
      FED = %w[risk.assessments].freeze # db/changefeeds
      BATCH = 5_000

      def initialize(admin)
        @admin = admin
      end

      def call
        found = @admin[Sequel[:information_schema][:tables]].where(table_schema: SCHEMAS, table_type: "BASE TABLE")
        tables = found.select_map(%i[table_schema table_name]).map { |table| table.join(".") } - KEPT - FED
        @admin.run("TRUNCATE #{tables.join(', ')} CASCADE")
        FED.each { |table| nil until @admin.execute_dui("DELETE FROM #{table} LIMIT #{BATCH}").zero? }
        @admin.run("DELETE FROM ledger.balances WHERE ledger_account_id IN " \
                   "(SELECT id FROM ledger.ledger_accounts WHERE owner_type != 'platform')")
        @admin.run("DELETE FROM ledger.ledger_accounts WHERE owner_type != 'platform'")
        @admin.run("UPDATE ledger.balances SET amount = 0, version = 0")
        @admin.run("UPDATE lake.beginning SET began = gen_random_uuid()") # and the data lake, where one runs
      end
    end
  end
end
