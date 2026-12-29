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

      # From Tax.summary.
      def tax_amounts(taxes)
        taxes.map { V1::TaxAmount.new(name: it[:name], percent_ppm: it[:percent_ppm], amount_minor: it[:amount]) }
      end
    end
  end
end
