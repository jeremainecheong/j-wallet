# frozen_string_literal: true

require "jwallet/core/emails_service"

RSpec.describe Jwallet::Core::EmailsService, :db do
  def v1 = Jwallet::Core::V1

  subject(:emails) { described_class.new(db:, demo_inbox: true) }

  let(:email) { "mail-#{SecureRandom.hex(6)}@example.com" }
  let(:owner) { "buyer:#{SecureRandom.uuid}" }

  def queued(recipient = email) = db[Jwallet::Mailer::Queue::TABLE].where(recipient:).order(:created_at).all

  def sign_in
    started = BuyerAccounts.start_sign_in(db, email:)
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]).fetch("account")
  end

  it "emails a code for each sign-in, and a welcome only the first time" do
    2.times { sign_in }
    expect(queued.map { it[:template] }).to contain_exactly("sign_in_code", "welcome", "sign_in_code")
    code = queued.find { it[:template] == "sign_in_code" }
    expect(code).to include(priority: 0)
    expect(code[:expires_at] - code[:created_at]).to be_within(5).of(600)
  end

  it "emails security notices when cards and sessions change" do
    buyer_id = sign_in["buyer_id"]
    card = SavedPaymentMethods.record(db, buyer_id:, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "visa",
                                          last4: "4242", exp_month: 1, exp_year: 2030)
    SavedPaymentMethods.remove(db, buyer_id:, id: card["id"])
    BuyerAccounts.sign_out_everywhere!(db, buyer_id)
    expect(queued.map { it[:template] }).to include("card_added", "card_removed", "signed_out_everywhere")
  end

  it "emails the shop's representative when an API key is created" do
    merchant_id = new_merchant
    db[Sequel[:onboarding][:people]].where(merchant_id:).delete
    db[Sequel[:onboarding][:people]].insert(id: SecureRandom.uuid, merchant_id:, relationship: "representative",
                                            first_name: "Mei", last_name: "Tan", email:)
    secret = Merchants.create_api_key(db, merchant_id:).fetch("secret")
    expect(queued.map { it[:template] }).to eq(["api_key_created"])
    expect(queued.first[:data].to_s).not_to include(secret)
  end

  it "lists and changes a buyer's choices" do
    list = emails.list_email_preferences(v1::ListEmailPreferencesRequest.new(owner:), nil).preferences
    expect(list.map { [it.category, it.enabled] }).to eq([["receipts", true], ["refunds", true], ["transfers", true],
                                                          ["requests", true], ["pickups", true], ["savings", true],
                                                          ["shops", true]])

    changed = emails.set_email_preference(v1::SetEmailPreferenceRequest.new(owner:, category: "refunds", enabled: false), nil)
    expect(changed.preferences.map(&:enabled)).to eq([true, false, true, true, true, true, true])
    back = emails.set_email_preference(v1::SetEmailPreferenceRequest.new(owner:, category: "refunds", enabled: true), nil)
    expect(back.preferences.map(&:enabled)).to all(be(true))
  end

  it "refuses to turn off security notices, or another kind of owner's emails" do
    %w[security sign_in payouts nope].each do |category|
      expect { emails.set_email_preference(v1::SetEmailPreferenceRequest.new(owner:, category:), nil) }
        .to raise_error(GRPC::InvalidArgument)
    end
    expect { emails.list_email_preferences(v1::ListEmailPreferencesRequest.new(owner: "x"), nil) }
      .to raise_error(GRPC::InvalidArgument)
  end

  it "shows the demo inbox only where it is switched on" do
    message = Jwallet::Mailer.render("welcome", {}, id: SecureRandom.uuid, to: email)
    Jwallet::Mailer::DemoInbox.deliver(db, message)
    listed = emails.list_demo_inbox(v1::ListDemoInboxRequest.new(recipient: email), nil).emails
    expect(listed.map { [it.subject, it.html] }).to eq([["Welcome to jwallet", ""]])
    expect(emails.get_demo_email(v1::GetDemoEmailRequest.new(id: message.id), nil).email.html).to include("<!doctype html>")
    expect { emails.get_demo_email(v1::GetDemoEmailRequest.new(id: "nope"), nil) }.to raise_error(GRPC::NotFound)

    off = described_class.new(db:, demo_inbox: false)
    expect { off.list_demo_inbox(v1::ListDemoInboxRequest.new, nil) }.to raise_error(GRPC::FailedPrecondition)
  end
end
