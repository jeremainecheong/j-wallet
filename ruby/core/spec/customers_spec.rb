# frozen_string_literal: true

RSpec.describe Customers, :db do
  let(:merchant) { new_merchant }
  let(:ana) { account("ana") }

  # A buyer with an email, a name and money.
  def account(name, balance: 100_000)
    email = "#{name}-#{SecureRandom.hex(6)}@example.com"
    code = BuyerAccounts.start_sign_in(db, email:)
    id = BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
    Identity.submit_profile(db, actor: "spec", key: SecureRandom.uuid, buyer_id: id, first_name: name.capitalize,
                                last_name: "Spec", country: "US")
    { id:, email:, wallet: new_wallet(balance:, owner_id: id, verified: false) }
  end

  # Pays the shop, then moves the order to when it happened in the story.
  def visit(buyer, amount = 1_000, days_ago: 0, shop: merchant)
    order_id = new_order(shop, amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: buyer[:wallet])
    if days_ago.positive?
      db[Orders::TABLE].where(id: order_id).update(completed_at: Sequel.lit("now() - ? * INTERVAL '1 day'",
                                                                            days_ago))
    end
    order_id
  end

  # A look at the figures now. The next read must not count as the same moment.
  def sync(shop = merchant)
    sleep 0.01
    db[described_class::SHOPS].where(merchant_id: shop).update(synced_at: nil)
    expect(described_class.sync(db, merchant_id: shop)).to be(true)
  end

  # Counts from the start again, for orders moved into the past.
  def recount
    db[described_class::SHOPS].where(merchant_id: merchant).update(synced_to: nil)
    sync
  end

  def list(**) = described_class.list(db, merchant_id: merchant, **)
  def row(buyer) = list(limit: 100)[:people].find { it[:buyer_id] == buyer[:id] }

  def agree(buyer, shared: true, messages: true, source: "PAID")
    described_class.choose(db, buyer_id: buyer[:id], merchant_id: merchant, shared:, messages:, source:)
  end

  def write(audience: "ALL", title: "We miss you", body: "The autumn beans are in.", key: SecureRandom.uuid, **)
    described_class.send_message(db, actor: "user:1", key:, merchant_id: merchant, audience:, title:, body:, **)
  end

  def link(shop)
    PaymentLinks.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, title: "Beans", pricing: "FIXED",
                            currency: "USD", amount: 1_900)
  end

  def emails(buyer)
    db[Jwallet::Mailer::Queue::TABLE].where(recipient: buyer[:email], template: "shop_message").all.each { it[:data] = JSON.parse(it[:data]) }
  end

  def campaign(id) = described_class.campaigns(db, merchant)[:campaigns].find { it[:id] == id }

  # Each customer's figures follow from their visits.
  after do
    db[described_class::PEOPLE].where(merchant_id: merchant).each do |person|
      kept = db[described_class::VISITS].where(merchant_id: merchant, buyer_id: person[:buyer_id])
      raise "visits do not add up" unless person[:visits] == kept.where(kept: true).count
      raise "spending does not add up" unless person[:spent] == kept.sum { paid - returned }.to_i
    end
  end

  describe "a shop with very many customers" do
    let(:kept) { db[described_class::Figures::KEPT].where(merchant_id: merchant) }

    before { stub_const("Customers::Figures::MANY", 1) }

    it "keeps the figures for a minute, and shows the list as it is now" do
      visit(ana, days_ago: 3)
      sync
      first = list
      expect(list.except(:people)).to eq(first.except(:people))

      visit(account("ben"))
      sync
      expect(list).to include(total: 1, people: [include(buyer_id: anything), include(buyer_id: ana[:id])])
      expect(list(limit: 1)[:weeks]).to eq(first[:weeks])

      kept.update(made_at: Time.now - 61, turn_at: Time.now - 61)
      expect(list).to include(total: 2, month: 2, newcomers: include(people: 0))
      expect(list).to include(total: 2)
    end

    it "lets one reader make them again while the others see the last ones" do
      visit(ana)
      sync
      list
      visit(account("ben"))
      sync
      kept.update(made_at: Time.now - 61)
      expect(list[:total]).to eq(1)
      kept.update(turn_at: Time.now - 61)
      expect(list[:total]).to eq(2)
    end

    it "is counted once when many open it for the first time at the same moment" do
      visit(ana)
      sync
      times = 0
      allow(described_class::Figures).to receive(:counts).and_wrap_original do |count, *args|
        times += 1
        sleep 0.3
        count.call(*args)
      end
      expect(Array.new(4) { Thread.new { list[:total] } }.map(&:value)).to eq([1] * 4)
      expect(times).to eq(1)
    end

    it "counts again at once when the shop changes what lapsed means" do
      visit(ana, days_ago: 20)
      sync
      expect(list[:groups]["LAPSED"][:count]).to eq(0)
      described_class.set_lapsed_days(db, merchant_id: merchant, days: 10)
      expect(list[:groups]["LAPSED"][:count]).to eq(1)
    end
  end

  describe "counting" do
    it "counts visits, spending and the last visit, and only once" do
      visit(ana, 1_000, days_ago: 20)
      visit(ana, 500, days_ago: 2)
      2.times { recount }
      expect(row(ana)).to include(visits: 2, spent: 1_500, group: "OCCASIONAL")
      expect(Time.now - row(ana)[:last_visit_at]).to be_within(60).of(2 * 86_400)
      visit(ana, 250)
      sync
      expect(row(ana)).to include(visits: 3, spent: 1_750)
    end

    it "takes refunds off, and drops a visit that was refunded in full" do
      visit(ana, 1_000)
      order_id = visit(ana, 500)
      sync
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(200))
      sync
      expect(row(ana)).to include(visits: 2, spent: 1_300)
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:)
      sync
      expect(row(ana)).to include(visits: 1, spent: 1_000, group: "NEW")
    end

    it "names what was bought, with its price, what had been paid ahead and what was refunded" do
      deal = { merchant_id: merchant, kind: "DEAL", paid: usd(5_000), value: 5_500, owner_id: ana[:id], name: "A deal" }
      ahead, credit = Jwallet::Shared::Db.transaction(db) { Prepaid.sell!(db, **deal) }
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: ahead[:id], wallet_id: ana[:wallet])
      order_id = new_order(merchant, 1_400)
      Jwallet::Shared::Db.transaction(db) { Prepaid.put!(db, order_id:, credit_ids: [credit[:id]]) }
      Payments.pay_with_prepaid(db, actor: "spec", key: SecureRandom.uuid, order_id:)
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(400))
      sync
      expect(described_class.find(db, merchant_id: merchant, customer_id: row(ana)[:id])[:visits]).to match(
        [include(order_id:, paid: 0, price: 1_400, prepaid: 1_400, refunded: 400),
         include(order_id: ahead[:id], reference: "A deal", paid: 5_000, price: 5_000, prepaid: 0, refunded: 0)]
      )
    end

    it "counts a subscription's renewal as spending, not as a visit" do
      visit(ana, 1_000)
      renewal = visit(ana, 2_500)
      db[Orders::TABLE].where(id: renewal).update(subscription_charge_id: SecureRandom.uuid)
      sync
      expect(row(ana)).to include(visits: 1, spent: 3_500)
    end

    it "hides somebody who got everything back" do
      order_id = visit(ana, 500)
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:)
      sync
      expect(list).to include(people: [], total: 0)
    end

    it "takes off what a dispute lost, and puts it back when that is reversed" do
      visit(ana, 1_000)
      payment_id = db[Payments::TABLE].where(order_id: visit(ana, 700)).get(:id)
      id = SecureRandom.uuid
      db[Disputes::DISPUTES].insert(id:, stripe_dispute_id: "dp_#{id}", stripe_charge_id: "ch_#{id}", payment_id:, amount: 700,
                                    merchant_id: merchant, currency: "USD", reason: "fraudulent", status: "LOST")
      sync
      expect(row(ana)).to include(visits: 1, spent: 1_000)
      db[Disputes::DISPUTES].where(id:).update(status: "WON", updated_at: Sequel::CURRENT_TIMESTAMP)
      sync
      expect(row(ana)).to include(visits: 2, spent: 1_700)
    end

    it "keeps shops apart, and catches up on a long history in steps" do
      stub_const("Customers::Sync::STEP", 2)
      other = new_merchant
      visit(ana, 300, shop: other)
      5.times { |i| visit(ana, 100, days_ago: i + 1) }
      recount
      expect(row(ana)).to include(visits: 5, spent: 500)
    end

    it "is right when several people look at once" do
      3.times { visit(ana, 100) }
      sleep 0.01
      results = race(6) { described_class.sync(db, merchant_id: merchant) }
      expect(results).to all(be(true).or(be_a(Jwallet::Shared::Db::RetriesExhausted)))
      sync
      expect(row(ana)).to include(visits: 3, spent: 300)
    end
  end

  describe "groups" do
    it "tells regulars, new, occasional and lapsed customers apart" do
      people = { "REGULAR" => [1, 10, 20, 30], "NEW" => [3], "OCCASIONAL" => [2, 9], "LAPSED" => [50, 60, 70, 80, 90] }
      buyers = people.to_h { |group, _| [group, account(group.downcase)] }
      people.each { |group, days| days.each { |days_ago| visit(buyers[group], 100, days_ago:) } }
      recount
      expect(buyers.transform_values { row(it)[:group] }).to eq(people.keys.to_h { [it, it] })
      expect(list[:groups].transform_values { it[:count] }).to eq(people.transform_values { 1 })
      expect(list(group: "LAPSED")[:people].map { it[:buyer_id] }).to eq([buyers["LAPSED"][:id]])
      described_class.set_lapsed_days(db, merchant_id: merchant, days: 100)
      expect(row(buyers["LAPSED"])[:group]).to eq("REGULAR")
    end

    it "sorts and pages" do
      buyers = [100, 300, 200].map { |amount| account("p").tap { |b| visit(b, amount) } }
      sync
      first = list(sort: "SPENT", limit: 2)
      expect(first[:people].map { it[:spent] }).to eq([300, 200])
      expect(first[:has_more]).to be(true)
      expect(list(sort: "SPENT", limit: 2, offset: 2)).to include(has_more: false, people: [include(buyer_id: buyers[0][:id])])
      expect { list(sort: "NAME") }.to raise_error(described_class::InvalidRequest)
    end
  end

  describe "who they are" do
    before do
      visit(ana)
      sync
    end

    it "is a code until the customer agrees, and again after they take it back" do
      expect(row(ana)).to include(name: nil, email: nil, code: /\A[0-9A-F]{6}\z/)
      agree(ana)
      expect(row(ana)).to include(name: "Ana", email: ana[:email], shared: true, messages: true)
      expect(list(contacts: false)[:people].first).to include(name: nil, email: nil)
      agree(ana, shared: false, messages: false, source: "WALLET")
      expect(row(ana)).to include(name: nil, email: nil, shared: false)
      expect(db[described_class::CONSENT_LOG].where(buyer_id: ana[:id]).order(:created_at).select_map(%i[shared source wording]))
        .to eq([[true, "PAID", 1], [false, "WALLET", 1]])
    end

    it "is searched only among those who share" do
      expect(list(query: "ana")[:people]).to be_empty
      expect(list(query: row(ana)[:code].downcase)[:people].size).to eq(1)
      agree(ana)
      expect(list(query: "ANA")[:people].size).to eq(1)
      expect(list(query: ana[:email])[:people].size).to eq(1)
      expect(list(query: "ana", contacts: false)[:people]).to be_empty
    end

    it "asks once per shop, and only somebody with an address" do
      order_id = visit(ana)
      ask = ->(buyer_id) { described_class.standing(db, buyer_id:, order_id:) }
      expect(ask[ana[:id]]).to include("asked" => false, "can_agree" => true, "merchant_name" => "Spec Shop")
      agree(ana, shared: false, messages: false)
      expect(ask[ana[:id]]).to include("asked" => true, "shared" => false)
      guest = SecureRandom.uuid
      expect(ask[guest]).to include("can_agree" => false)
      expect { agree({ id: guest }) }.to raise_error(described_class::InvalidRequest)
    end

    it "keeps notes of the shop's own customers and deletes them for good" do
      id = row(ana)[:id]
      note = described_class.add_note(db, merchant_id: merchant, customer_id: id, written_by: SecureRandom.uuid,
                                          body: " Oat milk ")
      expect(described_class.find(db, merchant_id: merchant,
                                      customer_id: id)[:notes]).to contain_exactly(include(body: "Oat milk"))
      other = new_merchant
      expect { described_class.find(db, merchant_id: other, customer_id: id) }.to raise_error(described_class::NotFound)
      expect { described_class.remove_note(db, merchant_id: other, note_id: note[:id]) }.to raise_error(described_class::NotFound)
      described_class.remove_note(db, merchant_id: merchant, note_id: note[:id])
      expect(db[described_class::NOTES].where(id: note[:id])).to be_empty
    end

    it "forgets a buyer everywhere" do
      agree(ana)
      write
      Jwallet::Shared::Db.transaction(db) { described_class.forget!(db, buyer_id: ana[:id]) }
      %i[PEOPLE VISITS CONSENTS CONSENT_LOG MESSAGES].each do |table|
        expect(db[described_class.const_get(table)].where(buyer_id: ana[:id])).to be_empty
      end
    end
  end

  describe "a message to a group" do
    let(:ben) { account("ben") }

    before do
      [ana, ben].each { visit(it) }
      sync
    end

    it "reaches only those who agreed, once per key and at most once a week" do
      agree(ana)
      key = SecureRandom.uuid
      id = write(key:)
      expect(write(key:)).to eq(id)
      expect(emails(ana).size).to eq(1)
      expect(emails(ana).first[:data]).to include("title" => "We miss you", "name" => "Ana", "merchant" => "Spec Shop")
      expect(emails(ben)).to be_empty
      expect(campaign(id)).to include(status: "DONE", sent: 1, came_back: 0)
      expect { write }.to raise_error(described_class::NotSendable) { expect(it.code).to eq("nobody_to_message") }
      db[described_class::CONSENTS].where(buyer_id: ana[:id]).update(last_message_at: Sequel.lit("now() - INTERVAL '8 days'"))
      write
      expect(emails(ana).size).to eq(2)
    end

    it "reaches their phone too, naming the shop only where they asked for details" do
      agree(ana)
      agree(ben, messages: false)
      push = Jwallet::Mailer::Push
      private_phone, open_phone, bens = [[ana, false], [ana, true], [ben, true]].map do |person, show_details|
        db[push::Devices::TABLE].returning(:id).insert(audience: "buyer", owner: "buyer:#{person[:id]}", show_details:,
                                                       endpoint_hash: Sequel.blob(SecureRandom.bytes(32)),
                                                       sealed: Sequel.blob("x")).first[:id]
      end
      write
      shown = db[push::Queue::TABLE].where(subscription_id: [private_phone, open_phone, bens])
                                    .select_hash(:subscription_id, :content).transform_values { JSON.parse(it) }
      expect(shown.keys).to contain_exactly(private_phone, open_phone)
      expect(shown[private_phone].values.join(" ")).not_to match(/Spec Shop|We miss you/)
      expect(shown[open_phone]).to include("title" => "Spec Shop", "body" => "We miss you",
                                           "path" => "/wallet?view=account#shops")
    end

    it "writes once a week however many people press at the same time" do
      agree(ana)
      race(6) { write }
      expect(emails(ana).size).to eq(1)
    end

    it "stops with one tap from the email, and can start again" do
      agree(ana)
      write
      code = emails(ana).first[:data].fetch("stop_code")
      expect(described_class.answer_by_code(db, code:,
                                                messages: false)).to include("merchant_name" => "Spec Shop", "messages" => false)
      db[described_class::CONSENTS].update(last_message_at: nil)
      expect { write }.to raise_error(described_class::NotSendable)
      expect(row(ana)).to include(shared: true, messages: false)
      expect(described_class.answer_by_code(db, code:, messages: true)).to include("messages" => true)
      agree(ana, shared: false, messages: false, source: "WALLET")
      expect { described_class.answer_by_code(db, code:, messages: true) }.to raise_error(described_class::NotFound)
      expect { described_class.answer_by_code(db, code: "nope", messages: false) }.to raise_error(described_class::NotFound)
    end

    it "sends nothing to somebody who switched shop messages off for good" do
      agree(ana)
      Jwallet::Mailer::Preferences.set(db, "buyer:#{ana[:id]}", "shops", false)
      write
      expect(emails(ana)).to be_empty
    end

    it "can go to one customer, who must have agreed" do
      agree(ana)
      write(audience: "ONE", customer_id: row(ana)[:id])
      expect(emails(ana).size).to eq(1)
      expect { write(audience: "ONE", customer_id: row(ben)[:id]) }.to raise_error(described_class::NotSendable) { |error|
        expect(error.code).to eq("customer_not_reachable")
      }
      expect { write(audience: "ONE", customer_id: SecureRandom.uuid) }.to raise_error(described_class::NotFound)
    end

    it "refuses web addresses, hidden characters and empty words" do
      agree(ana)
      ["Go to evil.com now", "evil.quest/x", "EVIL.SG", "https://x", "www.shop", ""].each do |body|
        expect { write(body:) }.to raise_error(described_class::InvalidRequest)
      end
      write(title: "Hi\u202E there", body: "We open at 8.30.\r\nSee you.Bye")
      expect(emails(ana).first[:data]).to include("title" => "Hi there", "body" => "We open at 8.30.\nSee you.Bye")
    end

    it "carries only the shop's own open payment link" do
      agree(ana)
      expect { write(payment_link_id: link(new_merchant)) }.to raise_error(PaymentLinks::NotFound)
      write(payment_link_id: link(merchant))
      expect(emails(ana).first[:data]).to include("link_code" => /\A\w{10}\z/)
    end

    it "counts the sales that followed within 14 days, less refunds" do
      agree(ana)
      agree(ben)
      id = write
      order_id = visit(ana, 800)
      sync
      expect(campaign(id)).to include(sent: 2, came_back: 1, sales: 800)
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(300))
      sync
      expect(campaign(id)).to include(sales: 500)
      expect(described_class.find(db, merchant_id: merchant,
                                      customer_id: row(ana)[:id])[:messages]).to contain_exactly(include(followed: true))
      db[described_class::MESSAGES].where(campaign_id: id).update(sent_at: Sequel.lit("now() - INTERVAL '15 days'"))
      recount
      expect(campaign(id)).to include(came_back: 0, sales: 0)
    end
  end

  describe "first-time customers" do
    def newcomers = list[:newcomers]

    it "came back when they were in on another day within 30 days" do
      again, late, same_day, before = %w[again late same before].map { account(it) }
      [[again, 60], [again, 40], [late, 100], [late, 60], [same_day, 50], [same_day, 50], [before, 200], [before, 190],
       [ana, 5], [ana, 3]].each { |buyer, days_ago| visit(buyer, days_ago:) }
      recount
      expect(newcomers).to include(people: 3, back: 1, people_before: 1, back_before: 1, reminder_after_days: nil)
      months = newcomers[:months]
      expect(months.size).to eq(6)
      expect(months.last).to include(settled: false)
      expect(months.sum { it[:people] }).to be_between(4, 5)
      described_class.set_automatic(db, actor: "user:1", merchant_id: merchant, audience: "FIRST", after_days: 4,
                                        title: "Hi", body: "Hi")
      expect(newcomers[:reminder_after_days]).to eq(4)
    end

    it "goes by the days of the shop's own clock" do
      Merchants.set_time_zone!(db, merchant_id: merchant, time_zone: "Pacific/Auckland")
      visit(ana, days_ago: 50)
      recount
      first = db[described_class::PEOPLE].where(merchant_id: merchant).get(:first_visit_at)
      midnight = Time.utc(first.year, first.month, first.day, 11) # just before a new day there, in either season
      db[described_class::PEOPLE].where(merchant_id: merchant).update(first_visit_at: midnight - 1800)
      db[described_class::VISITS].where(merchant_id: merchant).update(at: midnight - 1800)
      visit(ana)
      sync
      db[described_class::VISITS].where(merchant_id: merchant).exclude(at: midnight - 1800).update(at: midnight + 5400)
      expect(newcomers).to include(people: 1, back: 1)
    end
  end

  describe "a message that goes out by itself" do
    def automatic(audience, **)
      described_class.set_automatic(db, actor: "user:1", merchant_id: merchant, audience:, title: "Hello", body: "Come by.", **)
    end

    def started(days_ago)
      db[described_class::CAMPAIGNS].where(merchant_id: merchant).update(created_at: Sequel.lit("now() - ? * INTERVAL '1 day'",
                                                                                                days_ago))
    end

    # Goes round every shop with something on, as the sweep does.
    def round
      db[described_class::SHOPS].where(merchant_id: merchant).update(synced_at: nil)
      before = (merchant.delete("-").hex - 1).to_s(16).rjust(32, "0").sub(/(.{8})(.{4})(.{4})(.{4})/, '\1-\2-\3-\4-')
      described_class.run(db, after: before)
    end

    it "writes to customers as they lapse, not to those long gone, and once each time" do
      gone = account("gone")
      visit(gone, days_ago: 200)
      visit(ana, days_ago: 46)
      recount
      [gone, ana].each { agree(it) }
      automatic("LAPSED")
      round
      expect(emails(ana)).to be_empty # lapsed before it was turned on
      started(10)
      expect(round).to include(sent: 1)
      expect(round).to include(sent: 0)
      expect([emails(ana).size, emails(gone).size]).to eq([1, 0])
      automatic("LAPSED", payment_link_id: nil)
      db[described_class::CONSENTS].update(last_message_at: nil)
      expect(round).to include(sent: 0)
    end

    it "does not miss somebody who came back this morning" do
      visit(ana, days_ago: 46)
      recount
      agree(ana)
      automatic("LAPSED")
      started(10)
      visit(ana)
      expect(round).to include(sent: 0)
    end

    it "thanks for the Nth visit once the customer has left" do
      agree(ana)
      automatic("VISITS", after_visits: 2)
      started(10)
      visit(ana, days_ago: 3)
      visit(ana)
      recount
      expect(round).to include(sent: 0)
      db[Orders::TABLE].where(merchant_id: merchant).update(completed_at: Sequel.lit("completed_at - INTERVAL '2 hours'"))
      db[described_class::SHOPS].where(merchant_id: merchant).update(synced_to: nil)
      db[described_class::VISITS].where(merchant_id: merchant).delete
      expect(round).to include(sent: 1)
      expect(round).to include(sent: 0)
    end

    it "says hello some days after a first visit, to those who have not been back" do
      early, back, new = %w[early back new].map { account(it) }
      visit(early, days_ago: 30)
      [ana, back].each { visit(it, days_ago: 6) }
      visit(ana, days_ago: 6) # and a cake with it
      visit(back, days_ago: 1)
      visit(new, days_ago: 2)
      recount
      [early, ana, back, new].each { agree(it) }
      automatic("FIRST", after_days: 5)
      started(10)
      expect(round).to include(sent: 1)
      expect(round).to include(sent: 0)
      expect(emails(ana).size).to eq(1)
      expect { automatic("FIRST", after_days: 31) }.to raise_error(described_class::InvalidRequest)
      expect { automatic("FIRST") }.to raise_error(described_class::InvalidRequest)
    end

    it "tells each customer about their own reward, and says nothing where there is none" do
      Rewards.set_program(db, merchant_id: merchant, actor: "spec",
                              terms: { kind: "STAMPS", currency: "USD", every: 10, reward_amount: 500, min_purchase: 500,
                                       expiry_months: 6 })
      visit(ana)
      visit(poor = account("poor"), 100)
      sync
      [ana, poor].each { agree(it) }
      write(shows_reward: true)
      expect(emails(ana).first[:data]["reward"])
        .to include("credit" => 0, "stamps" => 1, "needed" => 9, "reward" => 500, "currency" => "USD", "expires_at" => String)
      expect(emails(poor).first[:data]).not_to have_key("reward")
      db[described_class::CONSENTS].where(merchant_id: merchant).update(last_message_at: nil)
      write
      expect(emails(ana).count { it[:data].key?("reward") }).to eq(1)
    end

    it "keeps one per moment: the same words change nothing, new words replace, stopping stops" do
      id = automatic("LAPSED")
      expect(automatic("LAPSED")).to eq(id)
      newer = described_class.set_automatic(db, actor: "user:1", merchant_id: merchant, audience: "LAPSED", title: "Hi",
                                                body: "New.")
      statuses = -> { described_class.campaigns(db, merchant)[:campaigns].to_h { [it[:id], it[:status]] } }
      expect(statuses.call).to eq(id => "DONE", newer => "ON")
      described_class.stop_automatic(db, merchant_id: merchant, audience: "LAPSED")
      expect(statuses.call.values).to eq(%w[DONE DONE])
      expect { automatic("VISITS", after_visits: 1) }.to raise_error(described_class::InvalidRequest)
      expect { automatic("REGULAR") }.to raise_error(described_class::InvalidRequest)
    end
  end
end
