# frozen_string_literal: true

# Tax as the dashboard and the till read it. Rates are parts per million:
# 88750 is 8.875%.
module TaxPresenter
  module_function

  def settings(settings)
    { "rates" => settings.rates.map { { "id" => it.id, "name" => it.name, "percent_ppm" => it.percent_ppm } },
      "default_rate" => settings.default_rate_id.presence, "inclusive" => settings.inclusive, "number" => settings.number }
  end

  # The tax inside a sale, by rate, in minor units.
  def amounts(taxes) = taxes.map { { "name" => it.name, "percent_ppm" => it.percent_ppm, "amount" => it.amount_minor } }
end
