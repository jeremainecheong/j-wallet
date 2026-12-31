# frozen_string_literal: true

module Jwallet
  module Demo
    # The shops' reports, once history is on its real days: anything worked
    # out while it was being written is thrown away and done again.
    class Reporting
      # Places people know, to name the audience's clock after.
      CLOCKS = %w[America/New_York America/Chicago America/Denver America/Los_Angeles America/Sao_Paulo Europe/Paris Europe/Athens
                  Asia/Dubai Asia/Kolkata Asia/Bangkok Asia/Singapore Asia/Tokyo Australia/Sydney].freeze
      # Without its epoch the feed fills ClickHouse again from the start (ruby/core/packs/reports).
      TABLES = %w[shops hours items accounts emails epochs positions loads].map { "reports.#{it}" }.freeze
      # The shops keep their books in Xero, in accounts a small shop would have.
      ACCOUNTS = { "BALANCE" => "095", "SALES" => "200", "REFUNDS" => "200", "TIPS" => "825", "SHIPPING" => "205", "TAX" => "820",
                   "GIFT_CARDS" => "830", "REWARDS" => "210", "FEES" => "404", "DISPUTES" => "408", "OTHER" => "429" }.freeze

      def initialize(db:, admin:)
        @db = db
        @admin = admin
      end

      def call(utc_offset:)
        @admin.run("TRUNCATE #{TABLES.join(', ')}")
        @admin[Sequel[:onboarding][:merchants]].update(time_zone: clock(utc_offset))
        Reports.sweep(@db, seconds: 60.0)
        shops = @admin[Sequel[:onboarding][:merchants]].select_map(:id)
        off = shops.reject { Reports.differences(@db, it).empty? }
        raise "the reports of #{off.join(', ')} do not match the ledger" if off.any?

        shops.each { Reports::Books.save(@db, merchant_id: it, program: "XERO", accounts: ACCOUNTS, untaxed: "Tax Exempt") }
        write_to_owners(shops)
      end

      # Every owner has yesterday and last month in the inbox, and gets the next ones when they are due.
      def write_to_owners(shops)
        owners = @admin[Sequel[:accounts][:memberships]].join(Sequel[:onboarding][:merchants], organisation_id: :organisation_id)
                                                        .where(role: "OWNER", Sequel[:merchants][:id] => shops)
        owners.select_map([Sequel[:merchants][:id], :user_id]).each do |merchant_id, user_id|
          Reports::Emails.choose(@db, merchant_id:, user_id:, every: %w[DAY MONTH])
        end
        @admin[Reports::Emails::TABLE].update(next_at: Sequel::CURRENT_TIMESTAMP)
        Reports::Emails.run(@db)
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
