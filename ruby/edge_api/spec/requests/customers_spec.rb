# frozen_string_literal: true

RSpec.describe "Dashboard customers", type: :request do
  let(:customers_stub) { instance_double(PB::CustomersService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}" }
  let(:ana) do
    PB::Customer.new(id: "c-1", code: "K7Q2AB", name: "Ana", email: "ana@example.com", group: "REGULAR", visits: 5, shared: true,
                     spent: usd(4_200))
  end
  let(:weeks) do
    [PB::CustomerWeek.new(starts_on: "2026-12-28", customers: 4, returning: 2), PB::CustomerWeek.new(starts_on: "2027-01-04")]
  end
  let(:first_visits) do
    PB::FirstVisits.new(people: 9, back: 4, reminder_after_days: 5,
                        months: [PB::FirstVisitMonth.new(starts_on: "2026-12-01", people: 2)])
  end
  let(:groups) { [PB::CustomerGroup.new(name: "REGULAR", count: 5, agreed: 3, reachable: 2)] }

  def usd(amount_minor) = PB::Money.new(amount_minor:, currency: "USD")
  def errors = json.fetch("error")

  before do
    CoreClient.stub!(customers: customers_stub)
    allow(customers_stub).to receive_messages(
      list_customers: PB::ListCustomersResponse.new(customers: [ana], groups:, weeks:, month: 4, first_visits:),
      get_customer: PB::GetCustomerResponse.new(
        customer: ana, visits: [PB::CustomerVisit.new(order_id: "o-1", paid: usd(900), reference: "Twine", price_minor: 1_200,
                                                      prepaid_minor: 300)],
        messages: [PB::CustomerMessage.new(id: "m-1", title: "Hi", followed: true)],
        notes: [PB::CustomerNote.new(id: "n-1", body: "Oat milk", written_by: "u-9")]
      ),
      add_customer_note: PB::CustomerNote.new(id: "n-2", body: "Figs"), remove_customer_note: PB::RemoveCustomerNoteResponse.new,
      set_lapsed_days: PB::SetLapsedDaysResponse.new, stop_automatic_message: PB::StopAutomaticMessageResponse.new,
      send_customer_message: PB::SendCustomerMessageResponse.new(campaign_id: "g-1"),
      set_automatic_message: PB::SetAutomaticMessageResponse.new(campaign_id: "g-2"),
      list_campaigns: PB::ListCampaignsResponse.new(
        groups:, campaigns: [PB::Campaign.new(id: "g-1", audience: "ALL", status: "DONE", sent: 9, came_back: 2,
                                              sales: usd(1_800))]
      )
    )
    allow(accounts_stub).to receive(:get_team)
      .and_return(PB::Team.new(members: [PB::Member.new(user_id: "u-9", name: "Wren", email: "wren@example.com")]))
    sign_in_as(:owner)
    member_of_organisation(:owner)
  end

  it "lists customers, their groups and how the weeks went" do
    get "#{base}/customers", params: { group: "regular", q: "ana", sort: "spent", offset: 25 }, headers: session_headers
    expect(json).to include("month" => 4, "contacts" => true,
                            "groups" => { "regular" => { "count" => 5, "agreed" => 3, "reachable" => 2 } },
                            "weeks" => [{ "starts_on" => "2026-12-28", "customers" => 4, "returning" => 2 },
                                        { "starts_on" => "2027-01-04", "customers" => 0, "returning" => 0 }])
    expect(json["first_visits"]).to include("people" => 9, "back" => 4, "people_before" => 0, "reminder_after_days" => 5,
                                            "months" => [{ "starts_on" => "2026-12-01", "people" => 2, "back" => 0,
                                                           "settled" => false }])
    expect(json["customers"].first).to include("name" => "Ana", "group" => "regular",
                                               "spent" => { "amount_minor" => 4_200, "currency" => "USD" })
    expect(customers_stub).to have_received(:list_customers)
      .with(having_attributes(merchant_id:, group: "REGULAR", query: "ana", sort: "SPENT", offset: 25,
                              with_contacts: true), any_args)
  end

  it "shows one customer with who wrote each note" do
    get "#{base}/customers/c-1", headers: session_headers
    expect(json["notes"]).to contain_exactly(include("body" => "Oat milk", "written_by" => "Wren"))
    expect(json).to include("visits" => [include("order_id" => "o-1", "reference" => "Twine", "price_minor" => 1_200,
                                                 "prepaid_minor" => 300, "refunded_minor" => 0)],
                            "messages" => [include("followed" => true)])
  end

  it "asks core for no contacts, and gives no notes, to those who may only look" do
    member_of_organisation(:viewer)
    get "#{base}/customers", headers: session_headers
    expect(customers_stub).to have_received(:list_customers).with(having_attributes(with_contacts: false), any_args)
    get "#{base}/customers/c-1", headers: session_headers
    expect(json).to include("contacts" => false, "notes" => [])
    post "#{base}/customers/c-1/notes", params: { body: "x" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "shows a cashier nothing" do
    member_of_organisation(:cashier)
    ["customers", "customers/c-1", "customer_messages"].each do |path|
      get "#{base}/#{path}", headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end
  end

  it "keeps and removes notes" do
    post "#{base}/customers/c-1/notes", params: { body: "Figs" }, headers: session_headers
    expect([response.status, json["body"]]).to eq([201, "Figs"])
    delete "#{base}/customers/c-1/notes/n-2", headers: session_headers
    expect(response).to have_http_status(:no_content)
    expect(customers_stub).to have_received(:remove_customer_note).with(having_attributes(merchant_id:, note_id: "n-2"), any_args)
  end

  it "sends a message once per key, and notes who did" do
    words = { audience: "lapsed", title: "Hi", body: "Come by" }
    post "#{base}/customer_messages", params: words, headers: session_headers
    expect(errors).to include("code" => "parameter_missing")
    post "#{base}/customer_messages", params: words, headers: session_headers.merge("Idempotency-Key" => "k-1")
    expect(response).to have_http_status(:created)
    expect(customers_stub).to have_received(:send_customer_message).once do |request, **|
      expect(request).to have_attributes(merchant_id:, audience: "LAPSED", title: "Hi", idempotency: have_attributes(key: "k-1"))
    end
    expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action: "customers.message_sent"), any_args)
    get "#{base}/customer_messages", headers: session_headers
    expect(json["campaigns"]).to contain_exactly(include("audience" => "all", "came_back" => 2, "after_visits" => nil))
  end

  it "says why nothing was sent" do
    allow(customers_stub).to receive(:send_customer_message)
      .and_raise(GRPC::FailedPrecondition.new("nobody", { "error-code" => "nobody_to_message" }))
    post "#{base}/customer_messages", params: { audience: "all", title: "Hi", body: "Hi" },
                                      headers: session_headers.merge("Idempotency-Key" => "k-1")
    expect(errors["code"]).to eq("nobody_to_message")
  end

  it "lets support thank one customer, and only owners and admins speak for the shop" do
    member_of_organisation(:support)
    headers = session_headers.merge("Idempotency-Key" => "k-1")
    post "#{base}/customer_messages", params: { audience: "one", customer_id: "c-1", title: "Hi", body: "Hi" }, headers: headers
    expect(response).to have_http_status(:created)
    post("#{base}/customer_messages", params: { audience: "all", title: "Hi", body: "Hi" }, headers:)
    expect(response).to have_http_status(:forbidden)
    put("#{base}/customer_messages/automatic/lapsed", params: { title: "Hi", body: "Hi" }, headers:)
    expect(response).to have_http_status(:forbidden)
    put("#{base}/customers/lapsed_days", params: { days: 30 }, headers:)
    expect(response).to have_http_status(:forbidden)
  end

  it "turns an automatic message on and off, and changes when a customer has lapsed" do
    put "#{base}/customer_messages/automatic/visits", params: { title: "Hi", body: "Hi", after_visits: 10 },
                                                      headers: session_headers
    expect(customers_stub).to have_received(:set_automatic_message)
      .with(having_attributes(audience: "VISITS", after_visits: 10), any_args)
    put "#{base}/customer_messages/automatic/first", params: { title: "Hi", body: "Hi", after_days: 5, shows_reward: true },
                                                     headers: session_headers, as: :json
    expect(customers_stub).to have_received(:set_automatic_message)
      .with(having_attributes(audience: "FIRST", after_days: 5, shows_reward: true), any_args)
    delete "#{base}/customer_messages/automatic/visits", headers: session_headers
    expect(response).to have_http_status(:no_content)
    put "#{base}/customers/lapsed_days", params: { days: 30 }, headers: session_headers
    expect(json).to eq("lapsed_days" => 30)
  end

  it "never reaches a merchant outside the organisation" do
    get "#{base}/customers", params: { merchant_id: SecureRandom.uuid }, headers: session_headers
    expect(response).to have_http_status(:not_found)
  end
end
