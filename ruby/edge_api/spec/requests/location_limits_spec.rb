# frozen_string_literal: true

# Managers and cashiers who are kept to some of a shop's locations. Core keeps
# each answer to the limit it is sent, so these make sure it is sent.
RSpec.describe "People kept to a location", type: :request do
  let(:till) { instance_double(PB::TillService::Stub) }
  let(:staff) { instance_double(PB::StaffService::Stub) }
  let(:refunds) { instance_double(PB::RefundsService::Stub) }
  let(:store) { instance_double(PB::StoreService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}" }
  let(:harbour) { PB::LocationLimit.new(location_ids: ["harbour"]) }
  let(:sale) { PB::TillSale.new(id: "s1", order_id: grpc_order.id) }
  let(:usd) { PB::Money.new(amount_minor: 0, currency: "USD") }

  def limited(role = :manager)
    permissions = { manager: %w[till.sell location.run], cashier: %w[till.sell] }.fetch(role)
    sign_in_as(role, locations: ["harbour"])
    member_of_organisation(role, permissions:, locations: ["harbour"])
  end

  def sent_limit(stub, method) = expect(stub).to(have_received(method).with(have_attributes(within: harbour), any_args))

  before { CoreClient.stub!(till:, staff:, refunds:, store:) }

  it "sends the limit with everything a manager reads and changes at the till" do
    limited
    # What the pages show is in till_spec.rb.
    allow(TillPresenter).to receive_messages(till: {}, sale: {}, day: {}, closing: {}, person: {})
    allow(till).to receive_messages(list_till_sales: PB::ListTillSalesResponse.new, get_till_sale: sale, cancel_till_sale: sale,
                                    get_till_day: PB::TillDay.new, get_till_closing: PB::TillClosing.new, get_till: PB::Till.new,
                                    list_till_closings: PB::ListTillClosingsResponse.new, sign_in_till: PB::SignInTillResponse.new)
    %w[sales sales/s1 day?from=1&to=2 closings/c1 closings].each do |path|
      get "/till/#{path}", headers: session_headers
      expect(response).to have_http_status(:ok), path
    end
    post "/till/sales/s1/cancel", headers: session_headers
    post "/till/person", params: { id: "p1", pin: "4821" }, headers: session_headers
    get "/till", headers: session_headers
    %i[list_till_sales cancel_till_sale get_till_day get_till_closing list_till_closings sign_in_till]
      .each { sent_limit(till, it) }
    expect(till).to have_received(:get_till_sale).with(have_attributes(within: harbour), any_args)
    expect(till).to have_received(:get_till).with(have_attributes(place: have_attributes(within: harbour)), any_args)
  end

  it "sends it with staff and hours, and lets a manager change both" do
    limited
    person = PB::StaffMember.new(id: "p1", name: "Wren", location_ids: ["harbour"])
    shift = PB::Shift.new(id: "h1", name: "Wren", started_at: Google::Protobuf::Timestamp.new(seconds: 1))
    allow(staff).to receive_messages(list_staff: PB::ListStaffResponse.new(staff: [person]), save_staff: person,
                                     remove_staff: person, list_shifts: PB::ListShiftsResponse.new, save_shift: shift,
                                     delete_shift: shift, get_staff_settings: PB::StaffSettings.new)
    allow(till).to receive_messages(get_till_people: PB::GetTillPeopleResponse.new)
    %w[staff shifts?from=1&to=2 staff_report?from=1&to=2 staff_settings].each do |path|
      get "#{base}/#{path}", headers: session_headers
      expect(response).to have_http_status(:ok), path
    end
    post "#{base}/staff", params: { name: "Wren", pin: "4821", locations: ["harbour"] }, headers: session_headers
    delete "#{base}/staff/p1", headers: session_headers
    post "#{base}/shifts", params: { staff: "p1", location: "harbour", started: 1 }, headers: session_headers
    delete "#{base}/shifts/h1", headers: session_headers
    %i[list_staff save_staff remove_staff list_shifts save_shift delete_shift].each { sent_limit(staff, it) }
    sent_limit(till, :get_till_people)
  end

  it "shows them only their own tills and locations" do
    limited(:cashier)
    locations = instance_double(PB::LocationsService::Stub)
    CoreClient.stub!(till:, locations:)
    both = %w[harbour mill]
    registers = both.map { PB::TillRegister.new(id: "at-#{it}", location_id: it) }
    allow(till).to receive_messages(list_till_registers: PB::ListTillRegistersResponse.new(registers:))
    places = both.map { PB::Location.new(id: it) }
    allow(locations).to receive_messages(list_locations: PB::ListLocationsResponse.new(locations: places))
    get "#{base}/tills", headers: session_headers
    expect(json["data"].pluck("id")).to eq(["at-harbour"])
    get "#{base}/locations", headers: session_headers
    expect(json["data"].pluck("id")).to eq(["harbour"])
  end

  it "keeps the rest of the business from a manager" do
    limited
    %w[/v1/orders /v1/payouts /v1/disputes].each do |path|
      get path, headers: session_headers
      expect(response).to have_http_status(:forbidden), path
    end
    patch "#{base}/staff_settings", params: { clock: true }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    post "#{base}/tills", params: { name: "Front" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    post "/v1/orders/#{grpc_order.id}/refunds", headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "lets a manager refund a sale of theirs, a cashier none" do
    limited
    order = grpc_order(status: :ORDER_STATUS_COMPLETED).tap { it.payment_id = "pay" }
    allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order:))
    allow(till).to receive(:get_till_sale).and_return(sale)
    refund = PB::Refund.new(id: "r1", order_id: order.id, status: :REFUND_STATUS_SUCCEEDED, payment_type: "WALLET", amount: usd)
    allow(refunds).to receive(:create_refund).and_return(PB::CreateRefundResponse.new(refund:))
    post "/till/sales/s1/refunds", params: { amount: 100 }, headers: session_headers("Idempotency-Key" => "k")
    expect(response).to have_http_status(:ok)
    sent_limit(till, :get_till_sale)
    expect(refunds).to have_received(:create_refund).once
    expect(accounts_stub).to have_received(:record_audit_event)
      .with(have_attributes(action: "refund.created", target: order.id), any_args)

    allow(till).to receive(:get_till_sale).and_raise(grpc_error(GRPC::NotFound, "sale not found", "resource_missing"))
    post "/till/sales/s2/refunds", headers: session_headers
    expect(response).to have_http_status(:not_found)
    limited(:cashier)
    post "/till/sales/s1/refunds", headers: session_headers
    expect(response).to have_http_status(:forbidden)
    post "/till/sales/s1/refunds", headers: auth_headers
    expect(response).to have_http_status(:unauthorized)
    expect(refunds).to have_received(:create_refund).once
  end

  it "shows the online store's orders only where they are handed over" do
    limited(:cashier)
    allow(StorePresenter).to receive(:store).and_return({})
    shop = PB::Store.new(merchant_id:, location_id: "mill")
    allow(store).to receive_messages(get_store: shop, list_store_queue: PB::ListStoreOrdersResponse.new, pause_store: shop)
    get "/till/orders", headers: session_headers
    expect(json["orders"]).to eq([])
    expect(store).not_to have_received(:list_store_queue)
    ["orders/o1/stage", "store/pause"].each do |path|
      post "/till/#{path}", params: { stage: "ready", minutes: 5 }, headers: session_headers
      expect(response).to have_http_status(:forbidden), path
    end
    get "/till/orders/closed", headers: session_headers
    expect(response).to have_http_status(:forbidden)
    shop.location_id = "harbour"
    post "/till/store/pause", params: { minutes: 5 }, headers: session_headers
    expect(response).to have_http_status(:ok)
  end

  it "passes on where someone may be when they are invited or changed" do
    sign_in_as(:owner)
    allow(accounts_stub).to receive_messages(change_member_role: PB::AccountsEmpty.new,
                                             create_invite: PB::CreateInviteResponse.new(invite: PB::Invite.new(within: harbour)))
    patch "#{base}/members/u1", params: { role: "manager", locations: ["harbour"] }, headers: session_headers
    patch "#{base}/members/u1", params: { role: "manager" }, headers: session_headers
    post "#{base}/invites", params: { email: "a@b.example", role: "cashier", locations: ["harbour"] }, headers: session_headers
    expect(json["locations"]).to eq(["harbour"])
    [harbour, nil].each do |within|
      expect(accounts_stub).to have_received(:change_member_role).with(have_attributes(role: "MANAGER", within:), any_args)
    end
    expect(accounts_stub).to have_received(:create_invite).with(have_attributes(within: harbour), any_args)
  end
end
