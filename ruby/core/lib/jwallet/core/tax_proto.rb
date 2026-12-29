# frozen_string_literal: true

module Jwallet
  module Core
    # Tax as protobuf messages, for the services that answer with it.
    module TaxProto
      V1 = Jwallet::Core::V1

      private

      def tax_settings(settings)
        rates = settings[:rates].map { V1::TaxRate.new(**it.slice(:id, :name, :percent_ppm)) }
        V1::TaxSettings.new(rates:, default_rate_id: settings[:default_rate_id].to_s, **settings.slice(:inclusive, :number))
      end

      # Fills in what one order was for, and who sold it. Needs @db. Returns proto.
      def itemize(proto)
        merchant = Merchants.find!(@db, proto.merchant_id)
        proto.merchant_name = merchant[:name].to_s
        proto.tax_number = merchant[:tax_number]
        lines = Orders.lines(@db, proto.id)
        proto.lines.concat(lines.map do |line|
          V1::OrderLine.new(**line.slice(:kind, :name, :quantity), detail: line[:detail].to_s, amount_minor: line[:amount],
                                                                   tax_minor: line[:tax])
        end)
        proto.taxes.concat(tax_amounts(::Tax.summary(lines)))
        proto
      end

      # From Tax.summary.
      def tax_amounts(taxes)
        taxes.map { V1::TaxAmount.new(name: it[:name], percent_ppm: it[:percent_ppm], amount_minor: it[:amount]) }
      end
    end
  end
end
