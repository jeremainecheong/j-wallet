# frozen_string_literal: true

module Till
  # The end of the day at a till.
  #
  #   GET  /till/closings/now  what this till took since the last closing
  #   POST /till/closings      {id}: closes this till. id is a UUID the till makes up; the same one closes once.
  #   GET  /till/closings      register, location, limit, starting_after: newest first
  #   GET  /till/closings/:id
  #
  # A cashier may close the till and sees how many sales there were, not the amounts.
  class ClosingsController < BaseController
    self.write_permission = "till.sell"
    SEES_MONEY = %w[business.view location.run].freeze
    before_action(only: %i[index show]) { allowed!(SEES_MONEY) }

    def now = show_one(till.get_open_till_day(V1::GetTillRequest.new(merchant_id:, place:), deadline:))

    def create
      request = V1::CloseTillDayRequest.new(merchant_id:, id: params[:id].to_s, place:, user_id: @team_session.user_id)
      show_one(till.close_till_day(request, deadline:))
    end

    def show
      show_one(till.get_till_closing(V1::GetTillClosingRequest.new(merchant_id:, within:, id: params[:id].to_s), deadline:))
    end

    def index
      request = V1::ListTillClosingsRequest.new(merchant_id:, within:, limit: params[:limit].to_i,
                                                register_id: params[:register].to_s, location_id: params[:location].to_s,
                                                starting_after: params[:starting_after].to_s)
      page = till.list_till_closings(request, deadline:)
      render json: { "object" => "list", "data" => page.closings.map { TillPresenter.closing(it, money: true) },
                     "has_more" => page.has_more }
    end

    private

    # Closings have their own list.
    def record_dashboard_action = nil

    def show_one(closing)
      render json: TillPresenter.closing(closing, money: SEES_MONEY.any? { @team_session.allows?(it) })
    end
  end
end
