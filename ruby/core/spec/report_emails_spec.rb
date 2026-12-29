# frozen_string_literal: true

require_relative "../packs/accounts/spec/support"

RSpec.describe Reports::Emails, :db do
  let(:owner) { new_user }
  let(:organisation) { new_organisation(owner:) }
  let(:shop) { organisation["test_merchant_id"] }
  let(:zone) { "Asia/Tokyo" }
  let(:admin) { Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL")) }
  let(:mail) { db[Jwallet::Mailer::Queue::TABLE].where(template: "sales_report").where(Sequel.like(:dedupe_key, "%/#{shop}/%")) }
  let(:yesterday) { Reports.calendar(db, shop)[:today] - 1 }

  before do
    skip "ADMIN_DATABASE_URL is not set" if ENV["ADMIN_DATABASE_URL"].to_s.empty?
    Merchants.set_time_zone!(db, merchant_id: shop, time_zone: zone)
  end

  # Moves the sales to noon of a day at the shop, and back: an old one left behind would be due for release in another test.
  def moved(day)
    ids = db[Ledger::POSTINGS].where(ledger_account_id: db[Ledger::ACCOUNTS].where(owner_id: shop).select(:id))
                              .distinct.select_map(:journal_id)
    [[Ledger::JOURNALS, :id], [Ledger::POSTINGS, :journal_id]].each do |table, id|
      admin[table].where(id => ids).update(created_at: if day
                                                         Sequel.lit("(?::DATE + '12:00'::TIME) AT TIME ZONE ?", day,
                                                                    zone)
                                                       else
                                                         Sequel.lit("now()")
                                                       end)
    end
  end

  def sell_yesterday(amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(shop, amount),
                                 wallet_id: new_wallet(balance: amount))
    moved(yesterday)
    yield
  ensure
    moved(nil)
    admin.disconnect
  end

  def choose(*every, user_id: owner) = described_class.choose(db, merchant_id: shop, user_id:, every:)
  def due! = db[described_class::TABLE].where(merchant_id: shop).update(next_at: Sequel.lit("now() - INTERVAL '1 minute'"))
  def plans = db[described_class::TABLE].where(merchant_id: shop).select_hash(:every, :next_at)

  def run
    due!
    # Other examples' shops are none of this one's business.
    described_class.run(db, limit: 1_000)
  end

  it "keeps each person's own choice" do
    expect(choose("WEEK", "DAY")).to eq(every: %w[DAY WEEK], address: db[Accounts::USERS].where(id: owner).get(:email))
    choose("MONTH", user_id: join(organisation, "VIEWER"))
    expect(choose("WEEK")[:every]).to eq(["WEEK"])
    expect(db[described_class::TABLE].where(merchant_id: shop).select_order_map(:every)).to eq(%w[MONTH WEEK])
    expect { choose("YEAR") }.to raise_error(Reports::InvalidRequest)
    expect { choose("DAY", user_id: join(organisation, "CASHIER")) }.to raise_error(Reports::InvalidRequest)
    expect { choose("DAY", user_id: new_user) }.to raise_error(Reports::InvalidRequest)
  end

  it "goes out at seven at the shop: tomorrow or today, on Monday, on the first" do
    choose("DAY", "WEEK", "MONTH")
    local = plans.transform_values { it.getlocal("+09:00") }
    expect(local.values).to all(have_attributes(hour: 7, min: 0))
    expect(local["DAY"] - Time.now).to be_between(0, 86_400)
    expect([local["WEEK"].wday, local["MONTH"].day]).to eq([1, 1])

    Merchants.set_time_zone!(db, merchant_id: shop, time_zone: "UTC")
    described_class.replan!(db, shop)
    expect(plans.values.map { it.utc.hour }).to all(eq(7))
  end

  it "sends yesterday's figures once, however often it runs" do
    choose("DAY")
    sell_yesterday(50_00) do
      2.times { run }
      expect(mail.count).to eq(1)
      sent = mail.first
      data = sent[:data].is_a?(String) ? JSON.parse(sent[:data]) : sent[:data].to_h
      expect(data).to include("every" => "DAY", "from" => yesterday.iso8601, "orders" => 1, "sales_minor" => 50_00,
                              "kept_minor" => 49_25, "before_minor" => 0)
      expect(sent[:recipient]).to eq(described_class.find(db, merchant_id: shop, user_id: owner)[:address])
      expect(plans["DAY"]).to be > Time.now
    end
  end

  it "says nothing about a day without sales, and plans the next" do
    choose("DAY")
    run
    expect(mail.count).to eq(0)
    expect(plans["DAY"]).to be > Time.now
  end

  it "stops when somebody leaves the team" do
    viewer = join(organisation, "VIEWER")
    choose("DAY", user_id: viewer)
    Accounts::Members.remove(db, **actor(organisation, owner), member_id: viewer)
    sell_yesterday(20_00) { run }
    expect(mail.count).to eq(0)
    expect(plans).to be_empty
  end
end
