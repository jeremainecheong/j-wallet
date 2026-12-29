# frozen_string_literal: true

RSpec.describe Subscriptions, ".use", :db do
  let(:day) { 24 * 60 * 60 }
  # Nine in the morning in New York.
  let(:start) { Time.utc(2027, 3, 10, 14) }
  let(:shop) { new_merchant.tap { Merchants.set_time_zone!(db, merchant_id: it, time_zone: "America/New_York") } }
  let(:buyer) { new_buyer }
  let(:daily) { { includes: "coffee", includes_count: 1, includes_every: "DAY" } }

  before { new_wallet(balance: 100_00, owner_id: buyer) }

  def new_buyer
    SecureRandom.uuid.tap { |id| db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email: "#{id}@example.com", stripe_customer_id: "cus_#{id}") }
  end

  def plan(included, **)
    Subscriptions::Plans.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, name: "Pass", amount: 25_00,
                                    currency: "USD", period_unit: "MONTH", included:, **)
  end

  def joined(on, now: start)
    due_today = on[:trial_days].positive? ? 0 : 25_00
    described_class.join(db, now:, actor: "spec", key: SecureRandom.uuid, plan_id: on[:id], buyer_id: buyer, method: "WALLET",
                             card_id: nil, due_today:)["subscription_id"]
  end

  def use(id, now: start, by: "BUYER", key: SecureRandom.uuid) = described_class.use(db, id:, by:, actor: "spec", key:, now:)

  def left(id, now: start)
    row = described_class.find!(db, id)
    described_class.uses_left(db, [row], Subscriptions::Plans.by_id(db, [row[:plan_id]]), now:)[id]
  end

  def refused(code) = raise_error(Subscriptions::Refused) { expect(it.code).to eq(code) }

  it "gives one a day, and the day is the shop's own" do
    id = joined(plan(daily))
    expect(left(id)).to eq(left: 1, more_at: Time.utc(2027, 3, 11, 5))
    use(id)
    # Eleven at night in New York, where it is still the same day.
    expect { use(id, now: Time.utc(2027, 3, 11, 4)) }.to refused("used_up")
    expect(left(id, now: Time.utc(2027, 3, 11, 4))[:left]).to eq(0)
    use(id, now: Time.utc(2027, 3, 11, 5))
    # The clocks go forward on the 14th, so that day is an hour shorter.
    expect(left(id, now: Time.utc(2027, 3, 14, 6))[:more_at]).to eq(Time.utc(2027, 3, 15, 4))
  end

  it "gives so many a period, and saves none up" do
    id = joined(plan({ includes: "class", includes_count: 3, includes_every: "PERIOD" }))
    2.times { use(id, now: start + (it * day)) }
    expect(left(id)).to eq(left: 1, more_at: Time.utc(2027, 4, 10, 14))
    db[Subscriptions::TABLE].where(id:).update(period_start: Time.utc(2027, 4, 10, 14), period_end: Time.utc(2027, 5, 10, 14))
    expect(left(id, now: Time.utc(2027, 4, 11))[:left]).to eq(3)
  end

  it "counts once for a repeated tap, and once for two phones at the same moment" do
    id = joined(plan(daily))
    first = use(id, key: "tap-#{id}")
    expect(use(id, key: "tap-#{id}")).to eq(first)
    described_class.undo_use(db, id: first[:id], merchant_id: shop)

    results = race(4) { use(id) }.map { it.is_a?(Hash) ? "used" : it.code }
    expect(results.tally).to eq("used" => 1, "used_up" => 3)
  end

  it "works on free days, and not while a payment is overdue, it is paused or it is over" do
    id = joined(plan(daily, trial_days: 7))
    expect(use(id)).to include(used_by: "BUYER")
    { "PAST_DUE" => "payment_due", "PAUSED" => "not_now" }.each do |status, code|
      db[Subscriptions::TABLE].where(id:).update(status:)
      expect { use(id, now: start + day) }.to refused(code)
      expect(left(id, now: start + day)).to eq(left: 0, more_at: nil)
    end
    described_class.cancel(db, id:, by: "SHOP", at_once: true, now: start)
    expect { use(id, now: start + day) }.to refused("not_now")
  end

  it "promises no more to somebody who is leaving before there is any" do
    id = joined(plan({ includes: "class", includes_count: 3, includes_every: "PERIOD" }))
    described_class.cancel(db, id:, by: "BUYER", now: start)
    expect(left(id)).to eq(left: 3, more_at: nil)
  end

  it "has nothing to use on a plan that includes nothing" do
    id = joined(plan(nil))
    expect(left(id)).to be_nil
    expect { use(id) }.to refused("nothing_included")
  end

  it "checks what a plan includes" do
    [{ includes: " " }, { includes: "x" * 41 }, { includes_count: 0 }, { includes_count: 101 },
     { includes_every: "HOUR" }].each do |wrong|
      expect { plan({ **daily, **wrong }) }.to raise_error(Subscriptions::InvalidRequest)
    end
  end
end
