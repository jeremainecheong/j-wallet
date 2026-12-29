# frozen_string_literal: true

RSpec.describe PersonalData::Cleanup, :db do
  subject(:cleanup) { described_class.new(db, as_of: "-1ms") }

  let(:codes) { Sequel[:identity][:sign_in_codes] }
  let(:requests) { Sequel[:help_desk][:requests] }

  before { db[PersonalData::CLEANUPS].delete }

  def code(days_ago)
    db[codes].insert(id: id = SecureRandom.uuid, email: "x@example.com", code_hash: Sequel.blob("x"), expires_at: Time.now,
                     created_at: Time.now - (days_ago * 86_400))
    id
  end

  it "has a rule for everything the public list promises" do
    expect(described_class.rules.map { it["key"] }).to match_array(described_class::TARGETS.keys)
  end

  it "removes what is too old and leaves the rest" do
    old = code(3)
    recent = code(1)
    expect(cleanup.call.fetch("sign_in_codes")).to be >= 1
    expect(db[codes].where(id: [old, recent]).select_map(:id)).to eq([recent])
  end

  it "runs each rule once a day, and sooner when it stopped half way" do
    3.times { code(3) }
    described_class.new(db, as_of: "-1ms", limit: 2).call
    # sign_in_codes had more to do, so it alone may run again now.
    expect(cleanup.call.fetch("sign_in_codes")).to be >= 1
    expect(cleanup.call).not_to include("sign_in_codes")
  end

  it "keeps an open conversation however old" do
    ids = %w[OPEN CLOSED].map do |state|
      HelpDesk.ask(db, id: id = SecureRandom.uuid, email: "#{id}@example.com", topic: "other", body: "Hello")
      db[requests].where(id:).update(state:, state_since: Time.now - (3 * 365 * 86_400))
      id
    end
    cleanup.call
    expect(db[requests].where(id: ids).select_map(:id)).to eq([ids.first])
  end

  it "forgets a guest's receipt address but not their payment" do
    order = new_order(new_merchant, 500)
    db[Sequel[:payments][:payment_attempts]].insert(
      id: SecureRandom.uuid, order_id: order, capture_method: "automatic", amount: 500, currency: "USD", status: "CAPTURED",
      stripe_payment_method_id: "pm_x", receipt_email: "guest@example.com", created_at: Time.now - (400 * 86_400)
    )
    cleanup.call
    expect(db[Sequel[:payments][:payment_attempts]].where(order_id: order).select_map(:receipt_email)).to eq([nil])
  end

  it "forgets an address given for a reward nobody came for" do
    visits = Sequel[:rewards][:visits]
    shop = new_merchant
    ids = [31, 29].map do |days|
      order_id = new_order(shop, 500)
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 500))
      payment_id = db[Payments::TABLE].where(order_id:).get(:id)
      db[visits].insert(payment_id:, merchant_id: shop, number: 0, paid: 500, created_at: Time.now - (days * 86_400),
                        claim_until: Time.now + 60, claim_email: "late@example.com")
      payment_id
    end
    cleanup.call
    expect(ids.map { |id| db[visits].where(payment_id: id).get(:claim_email) }).to eq([nil, "late@example.com"])
  end
end
