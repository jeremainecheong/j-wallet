# frozen_string_literal: true

module Till
  # GET  /till           what the till screen starts with
  # POST /till/settings  {tips}
  # GET  /till/day       {from, to}, unix seconds, and optionally register or location: one day's totals
  class RegistersController < BaseController
    self.write_permission = "payments.manage"
    before_action(only: :day) { allowed!(%w[business.view location.run]) } # a cashier sees sales, not what the shop earns

    def show = render(json: TillPresenter.till(till.get_till(V1::GetTillRequest.new(merchant_id:, place:), deadline:)))

    def update
      tips = { "true" => true, "false" => false }[params[:tips].to_s]
      raise api_error(400, "invalid_request_error", "parameter_invalid", "tips must be true or false", param: "tips") if tips.nil?

      render json: TillPresenter.till(till.set_till_tips(V1::SetTillTipsRequest.new(merchant_id:, tips:), deadline:))
    end

    def day
      from, to = %i[from to].map { Google::Protobuf::Timestamp.new(seconds: integer_param(it)) }
      request = V1::GetTillDayRequest.new(merchant_id:, within:, from:, to:, register_id: params[:register].to_s,
                                          location_id: params[:location].to_s)
      render json: TillPresenter.day(till.get_till_day(request, deadline:))
    end
  end
end
