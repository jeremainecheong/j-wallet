# frozen_string_literal: true

module Till
  # POST /till/sales/:sale_id/refunds {amount, reason}
  # An ordinary refund (V1::RefundsController), also for a manager, who may
  # refund what the tills at their locations sold and nothing else.
  class RefundsController < V1::RefundsController
    include SessionOnly

    self.write_permission = %w[payments.manage location.run].freeze

    before_action do
      request = V1::GetTillSaleRequest.new(merchant_id:, id: params[:sale_id].to_s, within: @team_session.within)
      params[:order_id] = CoreClient.till.get_till_sale(request, deadline: CoreClient.deadline).order_id
    end
  end
end
