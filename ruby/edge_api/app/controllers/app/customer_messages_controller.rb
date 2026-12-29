# frozen_string_literal: true

module App
  # Messages a shop sends its customers. Core only writes to those who agreed,
  # and at most once a week, whatever is asked for here.
  #
  #   GET     .../customer_messages  what was sent, what followed, who can be reached
  #   POST    .../customer_messages  audience (a group, all, or one with customer_id), title,
  #                                  body, payment_link_id; once per Idempotency-Key
  #   PUT     .../customer_messages/automatic/:moment  lapsed, or visits with after_visits
  #   DELETE  .../customer_messages/automatic/:moment
  class CustomerMessagesController < BaseController
    # Thanking one customer is part of looking after them; writing to many speaks for the shop.
    before_action do
      one = action_name == "create" && string_param(:audience) == "one"
      @organisation = require_permission!(if request.get? then "business.view"
                                          else one ? CustomersController::CONTACTS : "account.manage"
                                          end)
    end

    def index
      found = customers.list_campaigns(V1::ListCampaignsRequest.new(merchant_id:), deadline:)
      render json: CustomerPresenter.campaigns(found)
    end

    def create
      request = V1::SendCustomerMessageRequest.new(idempotency:, merchant_id:, audience: string_param(:audience).upcase,
                                                   customer_id: string_param(:customer_id), **words)
      id = customers.send_customer_message(request, deadline:).campaign_id
      record("customers.message_sent", target: string_param(:audience).downcase)
      render json: { "id" => id }, status: :created
    end

    def automatic
      request = V1::SetAutomaticMessageRequest.new(merchant_id:, actor: "user:#{user_id}", audience: moment, **words,
                                                   after_visits: params[:after_visits].to_i.clamp(0, 10_000),
                                                   after_days: params[:after_days].to_i.clamp(0, 10_000))
      id = customers.set_automatic_message(request, deadline:).campaign_id
      record("customers.automatic_on", target: moment.downcase)
      render json: { "id" => id }
    end

    def stop_automatic
      customers.stop_automatic_message(V1::StopAutomaticMessageRequest.new(merchant_id:, audience: moment), deadline:)
      record("customers.automatic_off", target: moment.downcase)
      head :no_content
    end

    private

    def customers = CoreClient.customers
    def merchant_id = merchant_of(@organisation)
    def moment = params[:moment].to_s.upcase

    def words
      { title: string_param(:title), body: string_param(:body), payment_link_id: string_param(:payment_link_id),
        shows_reward: params[:shows_reward] == true }
    end

    def idempotency
      key = request.headers[::V1::BaseController::IDEMPOTENCY_HEADER].to_s
      return V1::IdempotencyContext.new(actor: "user:#{user_id}", key:) if
        key.length.between?(1, ::V1::BaseController::MAX_IDEMPOTENCY_KEY)

      raise api_error(400, "invalid_request_error", "parameter_missing", "Idempotency-Key is required")
    end
  end
end
