# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/customers: who buys from a shop.
  # merchant_id picks which of the organisation's merchants, as on the rewards
  # page. Names, emails and notes are only for customers.manage; everyone else
  # on the team sees the same list with a code for each customer.
  #
  #   GET   ?group=&q=&sort=&offset=  a page of 25, the groups' counts, 12 weeks
  #   GET   /:id                      one customer: visits, notes, messages
  #   PUT   /lapsed_days              days: after how long without a visit a customer has lapsed
  class CustomersController < BaseController
    PAGE = 25
    CONTACTS = "customers.manage"

    before_action { @organisation = require_permission!(request.get? ? "business.view" : "account.manage") }

    def index
      request = V1::ListCustomersRequest.new(merchant_id:, group: string_param(:group).upcase, query: string_param(:q),
                                             sort: string_param(:sort).upcase, offset: params[:offset].to_i.clamp(0, 100_000),
                                             limit: PAGE, with_contacts:)
      render json: { **CustomerPresenter.page(customers.list_customers(request, deadline:)), "contacts" => with_contacts }
    end

    def show
      request = V1::GetCustomerRequest.new(merchant_id:, id: params[:id].to_s, with_contacts:)
      found = customers.get_customer(request, deadline:)
      notes = with_contacts && found.notes.any? ? CustomerPresenter.notes(found.notes, team_names) : []
      render json: { **CustomerPresenter.one(found), "contacts" => with_contacts, "notes" => notes }
    end

    def lapsed_days
      days = Integer(params[:days].to_s, 10, exception: false).to_i
      customers.set_lapsed_days(V1::SetLapsedDaysRequest.new(merchant_id:, days: days.clamp(0, 10_000)), deadline:)
      record("customers.lapsed_days", target: days.to_s)
      render json: { "lapsed_days" => days }
    end

    private

    def customers = CoreClient.customers
    def merchant_id = merchant_of(@organisation)
    def with_contacts = @organisation.permissions.include?(CONTACTS)

    def team_names
      accounts.get_team(actor, deadline:).members.to_h { [it.user_id, it.name.presence || it.email] }
    end
  end
end
