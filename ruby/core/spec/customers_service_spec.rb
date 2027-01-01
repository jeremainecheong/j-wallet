# frozen_string_literal: true

require "jwallet/core/customers_service"

RSpec.describe Jwallet::Core::CustomersService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "user:1", key: SecureRandom.uuid)
  def call(name, type, **) = customers.public_send(name, v1.const_get("#{type}Request").new(**), nil)

  subject(:customers) { described_class.new(db:) }

  let(:merchant_id) { new_merchant }
  let(:email) { "ana-#{SecureRandom.hex(6)}@example.com" }
  let(:buyer_id) do
    code = BuyerAccounts.start_sign_in(db, email:)
    BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
  end

  let(:order_id) { new_order(merchant_id, 1_200) }

  before do
    wallet_id = new_wallet(balance: 5_000, owner_id: buyer_id, verified: false)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:)
    sleep 0.01
  end

  def person = call(:list_customers, "ListCustomers", merchant_id:, with_contacts: true).customers.first

  def message(audience, **)
    call(:send_customer_message, "SendCustomerMessage", idempotency: idem, merchant_id:, audience:, title: "Hi", body: "Hi", **)
  end

  it "lists a customer, who is a code until they agree" do
    asked = call(:get_shop_consent, "GetShopConsent", buyer_id:, order_id:)
    expect(asked).to have_attributes(merchant_name: "Spec Shop", asked: false, can_agree: true)
    list = call(:list_customers, "ListCustomers", merchant_id:, with_contacts: true)
    expect(list).to have_attributes(complete: true, total: 1, weeks: have_attributes(size: 12), lapsed_days: 45)
    spent = v1::Money.new(amount_minor: 1_200, currency: "USD")
    expect(list.customers).to contain_exactly(have_attributes(visits: 1, group: "NEW", email: "", spent:))
    expect { message("ALL") }.to raise_error(GRPC::FailedPrecondition) { |error|
      expect(error.metadata).to include("error-code" => "nobody_to_message")
    }
  end

  it "hears yes, writes to them and hears stop" do
    call(:set_shop_consent, "SetShopConsent", buyer_id:, order_id:, shared: true, messages: true, source: "PAID")
    call(:add_customer_note, "AddCustomerNote", merchant_id:, customer_id: person.id, user_id: SecureRandom.uuid, body: "Figs")
    message("ONE", customer_id: person.id)
    found = call(:get_customer, "GetCustomer", merchant_id:, id: person.id, with_contacts: true)
    expect(found.customer).to have_attributes(email:, messages: true, reachable: false)
    bought = have_attributes(order_id:, price_minor: 1_200, prepaid_minor: 0, refunded_minor: 0)
    expect(found).to have_attributes(visits: [bought],
                                     notes: [have_attributes(body: "Figs")],
                                     messages: [have_attributes(title: "Hi", followed: false)])
    campaigns = call(:list_campaigns, "ListCampaigns", merchant_id:).campaigns
    expect(campaigns).to contain_exactly(have_attributes(sent: 1, automatic: false))

    code = db[Customers::CONSENTS].where(buyer_id:).get(:stop_code)
    stopped = call(:answer_by_stop_code, "AnswerByStopCode", code:, messages: false)
    expect(stopped).to have_attributes(messages: false, shared: true)
    shops = call(:list_shop_consents, "ListShopConsents", buyer_id:).shops
    expect(shops).to contain_exactly(have_attributes(merchant_id:, messages: false))
  end

  it "turns an automatic message on and off, and goes round" do
    call(:set_lapsed_days, "SetLapsedDays", merchant_id:, days: 30)
    call(:set_automatic_message, "SetAutomaticMessage", actor: "user:1", merchant_id:, audience: "LAPSED", title: "Hi",
                                                        body: "Come by")
    expect(call(:run_customer_messages, "RunCustomerMessages").next_merchant_id).not_to be_empty
    expect(call(:run_customer_messages, "RunCustomerMessages", after_merchant_id: "ffffffff-ffff-ffff-ffff-ffffffffffff"))
      .to have_attributes(next_merchant_id: "", sent: 0)
    call(:stop_automatic_message, "StopAutomaticMessage", merchant_id:, audience: "LAPSED")
    expect(call(:list_campaigns, "ListCampaigns",
                merchant_id:)).to have_attributes(lapsed_days: 30, campaigns: [have_attributes(status: "DONE")])
  end

  it "names what is wrong" do
    expect { call(:set_lapsed_days, "SetLapsedDays", merchant_id:, days: 1) }.to raise_error(GRPC::InvalidArgument)
    expect { call(:get_customer, "GetCustomer", merchant_id:, id: SecureRandom.uuid) }.to raise_error(GRPC::NotFound) { |error|
      expect(error.metadata).to include("error-code" => "resource_missing")
    }
    expect { call(:list_customers, "ListCustomers", merchant_id: SecureRandom.uuid) }.to raise_error(GRPC::NotFound)
  end
end
