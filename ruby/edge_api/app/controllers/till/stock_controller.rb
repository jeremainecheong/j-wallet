# frozen_string_literal: true

module Till
  # POST /till/items/:id/stock {count, seen}: whoever stands at the shelf says how many are left.
  # count null stops counting; seen is what their screen showed, so sales made meanwhile are kept.
  class StockController < BaseController
    self.write_permission = "till.sell"

    def update
      request = V1::SetTillItemStockRequest.new(merchant_id:, id: params[:id].to_s, stock: StockCount.from(params))
      render_resource(TillPresenter.item(till.set_till_item_stock(request, deadline:)))
    end
  end
end
