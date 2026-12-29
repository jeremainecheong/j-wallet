# frozen_string_literal: true

module Till
  # POST /till/items, POST /till/items/:id
  #   {name, price, and any of description, category, photo, online, options, stock, tax_rate}
  #   What is left out stays as it is.
  # POST /till/items/:id/archive
  class ItemsController < BaseController
    self.write_permission = "payments.manage"

    MAX_OPTIONS = 6
    MAX_CHOICES = 20
    KINDS = { "one" => :KIND_ONE, "any" => :KIND_ANY }.freeze

    def create = save("")
    def update = save(params[:id].to_s)

    def archive
      request = V1::ArchiveTillItemRequest.new(merchant_id:, id: params[:id].to_s)
      render_resource(TillPresenter.item(till.archive_till_item(request, deadline:)))
    end

    private

    def save(id)
      texts = { description: :description, category: :category, photo: :photo_id, tax_rate: :tax_rate_id }
              .filter_map { |given, field| [field, params[given].to_s] if params.key?(given) }.to_h
      online = { "true" => true, "false" => false }[params[:online].to_s]
      request = V1::SaveTillItemRequest.new(merchant_id:, id:, name: params[:name].to_s, price_minor: integer_param(:price),
                                            options: (options if params.key?(:options)),
                                            stock: (StockCount.from(params[:stock]) if params.key?(:stock)),
                                            **{ online: }.compact, **texts)
      render_resource(TillPresenter.item(till.save_till_item(request, deadline:)))
    end

    # [{id, name, kind: "one" or "any", choices: [{id, name, price, sold_out}]}]; ids only for those that exist.
    def options
      V1::ItemOptions.new(options: list(params[:options], MAX_OPTIONS).map do |option|
        kind = KINDS[option[:kind]] or raise bad_options
        choices = list(option[:choices], MAX_CHOICES).map do |choice|
          price = choice[:price]
          raise bad_options unless price.is_a?(Integer) && price.between?(0, 1_000_000)

          V1::ItemChoice.new(id: choice[:id].to_s, name: choice[:name].to_s, price_minor: price,
                             sold_out: choice[:sold_out] == true)
        end
        V1::ItemOption.new(id: option[:id].to_s, name: option[:name].to_s, kind:, choices:)
      end)
    end

    def list(given, most)
      return given if given.is_a?(Array) && given.size <= most && given.all?(ActionController::Parameters)

      raise bad_options
    end

    def bad_options
      api_error(400, "invalid_request_error", "parameter_invalid", "options is not a list of options", param: "options")
    end
  end
end
