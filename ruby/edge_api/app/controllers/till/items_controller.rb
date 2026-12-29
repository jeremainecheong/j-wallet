# frozen_string_literal: true

module Till
  # POST /till/items, POST /till/items/:id {name, price, tax_rate}, POST /till/items/:id/archive.
  class ItemsController < BaseController
    self.write_permission = "payments.manage"

    def create = save("")
    def update = save(params[:id].to_s)

    def archive
      request = V1::ArchiveTillItemRequest.new(merchant_id:, id: params[:id].to_s)
      render_resource(TillPresenter.item(till.archive_till_item(request, deadline:)))
    end

    private

    def save(id)
      request = V1::SaveTillItemRequest.new(merchant_id:, id:, name: params[:name].to_s, price_minor: integer_param(:price),
                                            tax_rate_id: params[:tax_rate].to_s)
      render_resource(TillPresenter.item(till.save_till_item(request, deadline:)))
    end
  end
end
