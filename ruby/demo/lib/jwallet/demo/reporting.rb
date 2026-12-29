# frozen_string_literal: true

module Jwallet
  module Demo
    # The shops' reports, once history is on its real days: anything worked
    # out while it was being written is thrown away and done again.
    class Reporting
      # Places people know, to name the audience's clock after.
      CLOCKS = %w[America/New_York America/Chicago America/Denver America/Los_Angeles America/Sao_Paulo Europe/Paris Europe/Athens
                  Asia/Dubai Asia/Kolkata Asia/Bangkok Asia/Singapore Asia/Tokyo Australia/Sydney].freeze
      TABLES = %w[shops hours items accounts].map { "reports.#{it}" }.freeze

      def initialize(db:, admin:)
        @db = db
        @admin = admin
      end

      def call(utc_offset:)
        @admin.run("TRUNCATE #{TABLES.join(', ')}")
        @admin[Sequel[:onboarding][:merchants]].update(time_zone: clock(utc_offset))
        Reports.sweep(@db, seconds: 60.0)
        off = @admin[Sequel[:onboarding][:merchants]].select_map(:id).reject { Reports.differences(@db, it).empty? }
        raise "the reports of #{off.join(', ')} do not match the ledger" if off.any?
      end

      # A place where the clock is that far from UTC today.
      def clock(utc_offset)
        CLOCKS.find do |zone|
          @db.get(Sequel.lit("extract(EPOCH FROM (now() AT TIME ZONE ?) - (now() AT TIME ZONE 'UTC'))::INT8", zone)) == utc_offset
        end || "UTC"
      end
    end
  end
end
