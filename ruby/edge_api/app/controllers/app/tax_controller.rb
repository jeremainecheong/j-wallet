# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/tax: a shop's sales tax. merchant_id
  # picks which of the organisation's merchants, as on the billing page.
  #
  #   GET               rates, which is the default, and how prices are written
  #   PUT               default_rate (empty for none), inclusive, number
  #   POST   rates      {name, percent_ppm}: add a rate
  #   POST   rates/:id  change it from the next sale on
  #   DELETE rates/:id  stop using it
  #
  # Each answers with the settings as they are now.
  class TaxController < BaseController
    before_action { @organisation = request.get? ? require_membership! : require_permission!("account.manage") }

    def show = answer(tax.get_tax_settings(V1::GetTaxSettingsRequest.new(merchant_id:), deadline:))

    def update
      inclusive = { "true" => true, "false" => false }[params[:inclusive].to_s]
      raise invalid("inclusive must be true or false", "inclusive") if inclusive.nil?

      request = V1::UpdateTaxSettingsRequest.new(merchant_id:, default_rate_id: string_param(:default_rate), inclusive:,
                                                 number: string_param(:number))
      changed("tax.changed", tax.update_tax_settings(request, deadline:))
    end

    def save_rate
      percent_ppm = Integer(params[:percent_ppm].to_s, 10, exception: false)
      raise invalid("percent_ppm must be a whole number", "percent_ppm") unless percent_ppm&.between?(0, 1_000_000)

      request = V1::SaveTaxRateRequest.new(merchant_id:, id: params[:id].to_s, name: string_param(:name), percent_ppm:)
      changed("tax.changed", tax.save_tax_rate(request, deadline:), target: string_param(:name))
    end

    def archive_rate
      changed("tax.changed", tax.archive_tax_rate(V1::ArchiveTaxRateRequest.new(merchant_id:, id: params[:id].to_s), deadline:))
    end

    private

    def tax = CoreClient.tax
    def merchant_id = merchant_of(@organisation)
    def answer(settings) = render(json: TaxPresenter.settings(settings))
    def invalid(message, param) = api_error(400, "invalid_request_error", "parameter_invalid", message, param:)

    def changed(action, settings, **)
      record(action, **)
      answer(settings)
    end
  end
end
