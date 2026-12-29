# frozen_string_literal: true

module Till
  # Orders placed ahead in the online store.
  # GET  /till/orders             paid ones to make and hand over, soonest first, with the store's own state
  # GET  /till/orders/closed      collected and cancelled ones, latest first
  # POST /till/orders/:id/stage   {stage}: new, preparing, ready or collected
  # POST /till/orders/:id/cancel  gives the customer all their money back
  class OrdersController < BaseController
    include AtTheStore

    self.write_permission = "till.sell"

    STAGES = %w[new preparing ready collected].freeze

    # As for any other refund.
    before_action(only: :cancel) { allowed!(%w[payments.manage location.run]) }
    # The store hands over at one place. Someone who may not be there has no business with its orders.
    before_action(except: :index) { store_here! }

    def index
      orders = shop.merchant_id.empty? || !@team_session.may_be_at?(shop.location_id) ? [] : queue
      render json: { "object" => "store_queue", "store" => StorePresenter.store(shop),
                     "orders" => orders.map { StorePresenter.order(it) } }
    end

    def closed
      page = paged { |cursor| store.list_closed_store_orders(V1::ListClosedStoreOrdersRequest.new(merchant_id:, **cursor), deadline:) }
      render_list(closed_till_orders_path, page.orders.map { StorePresenter.order(it) }, has_more: page.has_more)
    end

    def stage
      stage = STAGES.find { it == params[:stage] } or
        raise api_error(400, "invalid_request_error", "parameter_invalid", "stage must be one of #{STAGES.join(', ')}",
                        param: "stage")
      request = V1::MoveStoreOrderRequest.new(merchant_id:, id: params[:id].to_s, state: :"STORE_ORDER_STATE_#{stage.upcase}")
      render_resource(StorePresenter.order(store.move_store_order(request, deadline:)))
    end

    def cancel
      request = V1::CancelStoreOrderRequest.new(idempotency:, merchant_id:, id: params[:id].to_s)
      render_resource(StorePresenter.order(StoreCancellation.call(CoreClient, request, deadline:)))
    end

    private

    def queue = store.list_store_queue(V1::ListStoreQueueRequest.new(merchant_id:), deadline:).orders

    # The team's history is for changes to the business, not for every coffee. A refund is one.
    def record_dashboard_action = action_name == "cancel" ? super : nil
  end
end
