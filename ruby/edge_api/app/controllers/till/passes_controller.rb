# frozen_string_literal: true

module Till
  # GET  /till/passes           what customers used of their passes here today, newest first
  # POST /till/passes/:id/undo  gives one back
  class PassesController < BaseController
    self.write_permission = "till.sell"

    def index
      found = service.list_subscription_uses(V1::ListSubscriptionUsesRequest.new(merchant_id:), deadline:)
      render_resource({ "object" => "passes_today", "offered" => found.offered, "uses" => found.uses.map { present(it) } })
    end

    def undo
      request = V1::UndoSubscriptionUseRequest.new(merchant_id:, id: params[:id].to_s)
      render_resource(present(service.undo_subscription_use(request, deadline:).use))
    end

    private

    def service = CoreClient.subscriptions

    def present(use)
      SubscriptionPresenter.use(use, contacts: @team_session.allows?(::V1::SubscriptionsController::CONTACTS))
    end
  end
end
