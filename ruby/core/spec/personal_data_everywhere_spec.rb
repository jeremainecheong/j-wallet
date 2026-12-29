# frozen_string_literal: true

# Someone who used everything: subscriptions, savings pots, notifications and
# a shop's messages.
RSpec.describe PersonalData, :db do
  let(:email) { "ines-#{SecureRandom.hex(6)}@example.com" }
  let(:shop) { new_merchant }
  let(:card) do
    SavedPaymentMethods.record(db, buyer_id:, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "visa", last4: "4242",
                                   exp_month: 12, exp_year: 2040)["id"]
  end
  let(:subscription) { join }
  let(:pot) do
    Savings.create(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, name: "Surprise for Ben", first: usd(20_00))
  end
  let!(:buyer_id) do
    started = BuyerAccounts.start_sign_in(db, email:)
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]).dig("account", "buyer_id")
  end
  let!(:wallet) { new_wallet(balance: 45_00, owner_id: buyer_id) }

  def join
    plan = Subscriptions::Plans.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, name: "Coffee pass",
                                           amount: 25_00, currency: "USD", period_unit: "MONTH")
    due_today = Subscriptions.offer(db, code: plan[:code], buyer_id:)[:due_today]
    Subscriptions.join(db, actor: "spec", key: SecureRandom.uuid, plan_id: plan[:id], buyer_id:, method: "WALLET", card_id: nil,
                           due_today:)["subscription_id"]
  end

  def turn_on_notifications
    endpoint_hash = Sequel.blob(SecureRandom.bytes(32))
    db[Sequel[:integration][:push_subscriptions]].insert(audience: "buyer", owner: "buyer:#{buyer_id}", endpoint_hash:,
                                                         sealed: Sequel.blob("x"))
  end

  def plan(from, to, note)
    id = SecureRandom.uuid
    db[Schedules::TABLE].insert(id:, wallet_id: from, to_wallet_id: to, amount: 5_00, currency: "USD", note:, every: "MONTH",
                                first_on: Date.new(2030, 1, 1), next_on: Date.new(2030, 1, 1), next_at: Time.utc(2030, 1, 1, 9),
                                time_zone: "Asia/Singapore")
    id
  end

  def order_ahead(**who)
    order_id = new_order(shop, 5_00)
    db[Sequel[:orders][:store_orders]].insert(id: order_id, order_id:, merchant_id: shop, code: SecureRandom.hex(4), number: "42",
                                              customer: "Ines", note: "Oat milk", lines: "[]", asap: true, pickup_at: Time.now,
                                              prep_minutes: 5, **who)
    order_id
  end

  def confirmed(action)
    started = described_class.start_confirmation(db, buyer_id:, action:)
    { buyer_id:, confirmation_id: started["sign_in_id"], code: started["code"] }
  end

  def blockers = described_class::Blockers.of(db, buyer_id)

  before do
    subscription
    pot
    db[Sequel[:subscriptions][:uses]].insert(id: SecureRandom.uuid, subscription_id: subscription, merchant_id: shop,
                                             counts_from: Time.now, used_at: Time.now, used_by: "BUYER")
    turn_on_notifications
    rent = plan(wallet, new_wallet, "Rent")
    db[Schedules::RUNS].insert(schedule_id: rent, due_on: Date.new(2029, 12, 1), status: "MISSED", amount: 5_00, note: "Rent")
    db[Sequel[:wallet][:auto_topups]].insert(wallet_id: wallet, card_id: card,
                                             threshold: 10_00, amount: 25_00, monthly_cap: 100_00,
                                             currency: "USD")
    db[Sequel[:wallet][:budgets]].insert(id: SecureRandom.uuid, wallet_id: wallet, amount: 100_00, time_zone: "UTC")
    db[Sequel[:risk][:devices]].insert(buyer_id:, device_key: "a1b2")
    order_ahead(buyer_id:)
    order_ahead(email:)
    Customers.choose(db, buyer_id:, merchant_id: shop, shared: true, messages: true, source: "WALLET")
  end

  it "puts all of it in the download" do
    copy = JSON.parse(Zlib.gunzip(described_class.download(db, **confirmed("download"))))
    expect(copy).to include(
      "subscriptions" => [include("plan" => "Coffee pass", "amount" => "25.00", "status" => "active")],
      "uses_of_your_passes" => [include("plan" => "Coffee pass")],
      "savings_pots" => [include("name" => "Surprise for Ben", "amount" => "20.00")],
      "savings_moves" => [include("pot" => "Surprise for Ben", "amount" => "20.00")],
      "planned_payments" => [include("amount" => "5.00", "note" => "Rent", "how_often" => "month", "next_on" => "2030-01-01")],
      "planned_payments_so_far" => [include("status" => "missed", "note" => "Rent")],
      "automatic_top_ups" => [include("when_below" => "10.00", "at_most_a_month" => "100.00", "paid_with" => "card")],
      "budgets" => [include("spent_at" => "everything", "amount" => "100.00")],
      "what_you_share_with_shops" => [include("name_and_email" => true, "may_write_to_you" => true)],
      "every_answer_you_gave_shops" => [include("asked_in" => "wallet")],
      "orders_to_pick_up" => Array.new(2) { include("name_given" => "Ines", "note" => "Oat milk") },
      "browsers_you_signed_in_from" => [include("first_seen_at" => a_string_matching(/Z\z/))],
      "devices_with_notifications" => [include("shows_amounts" => false)]
    )
  end

  it "covers a gift card and what it paid for" do
    order, credit = Jwallet::Shared::Db.transaction(db) do
      Prepaid.sell!(db, merchant_id: shop, kind: "GIFT_CARD", paid: usd(5_00), value: 5_00, owner_id: buyer_id, name: "Gift card")
    end
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid,
                                 order_id: order[:id], wallet_id: new_wallet(balance: 5_00))
    lunch = new_order(shop, 5_00)
    Jwallet::Shared::Db.transaction(db) { Prepaid.put!(db, order_id: lunch, credit_ids: [credit[:id]]) }
    Payments.pay_with_prepaid(db, actor: "spec", key: SecureRandom.uuid, order_id: lunch, buyer_id:, receipt_email: email)

    copy = described_class::Copy.new(db, buyer_id).to_h
    expect(copy["gift_cards_and_prepaid_money"]).to contain_exactly(include("worth" => "5.00", "amount" => "0.00"))
    expect(copy["payments"]).to include(include("paid_with" => "prepaid", "amount" => "5.00"))
    db.transaction { described_class::Erasure.new(db, BuyerAccounts.find_row!(db, buyer_id)).call }
    expect(db[Payments::TABLE].where(order_id: lunch).get(:receipt_email)).to be_nil
  end

  it "ends payments planned by them and to them, and forgets the notes" do
    to_them = plan(new_wallet, wallet, "Allowance")
    db.transaction { described_class::Erasure.new(db, BuyerAccounts.find_row!(db, buyer_id)).call }
    theirs = db[Schedules::TABLE].where(wallet_id: wallet)
    expect(theirs.select_map(%i[status note next_at])).to eq([["ENDED", "", nil]])
    expect(db[Schedules::RUNS].where(schedule_id: theirs.select(:id)).get(:note)).to eq("")
    expect(db[Schedules::TABLE].where(id: to_them).get(%i[status note])).to eq(%w[ENDED Allowance])
    expect(db[Sequel[:wallet][:budgets]].where(wallet_id: wallet).count).to eq(0)
  end

  it "waits while our staff look at something of theirs" do
    review = { id: SecureRandom.uuid, assessment_id: SecureRandom.uuid, operation: "transfer", subject: "transfer:#{buyer_id}" }
    db[Sequel[:risk][:reviews]].insert(**review, buyer_id:, status: "OPEN", score: 60, reasons: "[]", amount: 1, currency: "USD")
    expect(blockers).to include("account_stopped")
  end

  it "waits for the money in the pot and the subscription" do
    expect(blockers).to eq(%w[money_left subscription_open])
  end

  it "leaves nothing of it that names them" do
    db[Subscriptions::TABLE].where(id: subscription)
                            .update(status: "CANCELED", canceled_at: Time.now, due_at: nil, method: "CARD", card_id: card)
    Savings.close(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, pot_id: pot)
    expect(blockers).to eq(%w[money_left])
    Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet, to_wallet_id: new_wallet,
                        amount: usd(20_00))
    described_class.schedule_deletion(db, **confirmed("delete"))
    db[described_class::DELETIONS].where(buyer_id:).update(due_at: Time.now - 60)
    described_class::Schedule.new(db).run_due

    expect(db[Savings::POTS].where(id: pot).get(:name)).to eq("Pot")
    expect(db[Subscriptions::TABLE].where(id: subscription).get(:card_id)).to be_nil
    tables = [Customers::PEOPLE, Customers::CONSENTS, Customers::CONSENT_LOG, SavedPaymentMethods::TABLE,
              Sequel[:risk][:devices]]
    left = tables.sum { db[it].where(buyer_id:).count }
    left += db[Sequel[:integration][:push_subscriptions]].where(owner: "buyer:#{buyer_id}").count
    expect(left).to eq(0)
    expect(db[Sequel[:orders][:store_orders]].where(merchant_id: shop).select_map(%i[customer email note]))
      .to eq([["Customer", nil, ""]] * 2)
  end
end
