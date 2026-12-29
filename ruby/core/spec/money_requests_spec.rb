# frozen_string_literal: true

RSpec.describe MoneyRequests, :db do
  # A buyer who signed in with an email.
  let(:person_type) { Data.define(:id, :email, :wallet) }
  let(:ines) { person }
  let(:maya) { person(balance: 10_000) }
  let(:theo) { person(balance: 10_000) }

  def person(balance: 0, verified: true, email: "#{SecureRandom.hex(6)}@example.com")
    id = SecureRandom.uuid
    db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email:)
    person_type.new(id:, email:, wallet: new_wallet(balance:, verified:, owner_id: id))
  end

  # shares: {person or email => cents}
  def ask(shares, by: ines, own: 0, note: "Dinner", key: SecureRandom.uuid, total: own + shares.values.sum, order_id: nil)
    list = shares.map { |who, cents| { email: who.is_a?(String) ? who : who.email, amount_minor: cents } }
    described_class.create(db, actor: "spec", key:, requester_id: by.id, total: usd(total), own_share: own, shares: list, note:,
                               order_id:)
  end

  def shares(ask_id) = described_class.ask!(db, ask_id)[:shares]
  def request_id(ask_id, who = nil) = (who ? shares(ask_id).find { it[:payer_email] == who.email } : shares(ask_id).first)[:id]
  def pay(id, by, key: SecureRandom.uuid) = described_class.pay(db, actor: "spec", key:, request_id: id, buyer_id: by.id)
  def incoming(who) = described_class.incoming(db, buyer_id: who.id)
  def statuses(ask_id) = shares(ask_id).to_h { [it[:payer_email], it[:status]] }

  def age(id, column, interval)
    db[described_class::REQUESTS].where(id:).update(column => Sequel.lit("now() - ?::INTERVAL", interval))
  end

  def events(id) = db[Jwallet::Shared::Outbox::TABLE].where(partition_key: id).order(:created_at).select_map(:event_type)

  describe ".create" do
    it "splits a bill to the cent and shows each person their share" do
      id = ask({ maya => 3_333, theo => 3_333 }, own: 3_334)
      expect(described_class.ask!(db, id)).to include(total: 10_000, own_share: 3_334, note: "Dinner")
      expect(statuses(id)).to eq(maya.email => "OPEN", theo.email => "OPEN")
      expect(incoming(maya)).to contain_exactly(a_hash_including(amount: 3_333, total: 10_000, requester_email: ines.email,
                                                                 for_viewer: true, known: false))
      expect(events(request_id(id, maya))).to eq(["wallet.request.created"])
    end

    it "refuses shares that are a cent off, in either direction" do
      expect { ask({ maya => 3_333 }, own: 3_333, total: 6_667) }.to raise_error(described_class::InvalidRequest, /add up/)
      expect { ask({ maya => 3_334 }, own: 3_334, total: 6_667) }.to raise_error(described_class::InvalidRequest, /add up/)
      expect { ask({ maya => 500 }, own: -100, total: 400) }.to raise_error(described_class::InvalidRequest, /negative/)
      expect { ask({ maya => 0 }, total: 0) }.to raise_error(described_class::InvalidRequest)
    end

    it "makes one ask per idempotency key, and refuses the key for another" do
      key = SecureRandom.uuid
      first = ask({ maya => 500 }, key:)
      expect(ask({ maya => 500 }, key:)).to eq(first)
      expect(incoming(maya).size).to eq(1)
      expect { ask({ maya => 600 }, key:) }.to raise_error(Idempotency::KeyReused)
    end

    it "refuses yourself, the same person twice, nobody, and bad addresses" do
      expect { ask({ ines => 500 }) }.to raise_error(described_class::InvalidRequest, /yourself/)
      expect { ask({ maya => 500, " #{maya.email.upcase}" => 500 }) }.to raise_error(described_class::InvalidRequest, /once/)
      expect { ask({}, total: 500) }.to raise_error(described_class::InvalidRequest)
      expect { ask({ "maya" => 500 }) }.to raise_error(described_class::InvalidRequest, /not an email/)
    end

    it "keeps links and long text out of notes" do
      ["see https://evil.example", "go to www.evil.example", "pay at evil.co/now", "x" * 81].each do |note|
        expect { ask({ maya => 500 }, note:) }.to raise_error(described_class::InvalidRequest)
      end
      expect(described_class.ask!(db,
                                  ask({ maya => 500 },
                                      note: " Taxi\n 7.30 to St. Ann's "))[:note]).to eq("Taxi 7.30 to St. Ann's")
    end

    it "wants to know who is asking first, and refuses guests" do
      expect { ask({ maya => 500 }, by: person(verified: false)) }.to raise_error(Identity::LimitExceeded, /name and country/)
      guest = person_type.new(id: SecureRandom.uuid, email: nil, wallet: nil)
      expect { ask({ maya => 500 }, by: guest) }.to raise_error(BuyerAccounts::NotFound)
    end

    it "stops someone pestering one person, or many" do
      5.times { ask({ maya => 100 }) }
      expect { ask({ maya => 100 }) }.to raise_error(described_class::TooMany, /waiting/)
      crowd = ->(n) { Array.new(n) { ["#{SecureRandom.hex(5)}@example.com", 100] }.to_h }
      2.times { ask(crowd.call(20)) }
      expect { ask(crowd.call(16)) }.to raise_error(described_class::TooMany, /tomorrow/)
      ask(crowd.call(15))
    end
  end

  describe "splitting a past payment" do
    let(:ines) { person(balance: 20_000) }
    let(:order_id) do
      new_order(new_merchant, 9_000).tap do |id|
        Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: id, wallet_id: ines.wallet)
      end
    end

    it "names the shop, and never asks for more than was paid" do
      id = ask({ maya => 3_000, theo => 3_000 }, own: 3_000, order_id:)
      expect(described_class.ask!(db, id)).to include(merchant_name: "Spec Shop", order_id:)
      expect { ask({ maya => 3_001 }, order_id:) }.to raise_error(described_class::InvalidRequest, /left to split/)
      described_class.close(db, requester_id: ines.id, ask_id: id, request_id: request_id(id, theo))
      ask({ maya => 6_000 }, order_id:)
    end

    it "counts what the shop refunded" do
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(4_000))
      expect { ask({ maya => 5_001 }, order_id:) }.to raise_error(described_class::InvalidRequest, /left to split/)
      ask({ maya => 5_000 }, order_id:)
    end

    it "leaves out what a reward at the shop covered, and gives it no weight in a refund" do
      shop = new_merchant
      Rewards.set_program(db, merchant_id: shop, actor: "spec",
                              terms: { kind: "CASHBACK", currency: "USD", percent_bps: 1_000, min_purchase: 0, expiry_months: 6 })
      pay = lambda do |amount, reward|
        new_order(shop, amount).tap do |id|
          Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: id, wallet_id: ines.wallet, reward:)
        end
      end
      pay.call(10_000, 0)
      lunch = pay.call(3_000, 1_000)

      expect { ask({ maya => 2_001 }, order_id: lunch) }.to raise_error(described_class::InvalidRequest, /left to split/)
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: lunch, amount: usd(500))
      expect { ask({ maya => 1_501 }, order_id: lunch) }.to raise_error(described_class::InvalidRequest, /left to split/)
      ask({ maya => 1_500 }, order_id: lunch)
    end

    it "refuses a payment someone else made, or one not made yet" do
      expect { ask({ maya => 100 }, by: theo, order_id:) }.to raise_error(described_class::InvalidRequest, /you made/)
      expect { ask({ maya => 100 }, order_id: new_order(new_merchant, 500)) }.to raise_error(described_class::InvalidRequest)
      expect { ask({ maya => 100 }, order_id: "nope") }.to raise_error(described_class::InvalidRequest)
    end
  end

  describe ".pay" do
    it "moves the share once, however often and with whatever keys it is paid" do
      id = request_id(ask({ maya => 2_500 }))
      first = pay(id, maya)
      expect(pay(id, maya)).to eq(first)
      expect([balance_of(maya.wallet), balance_of(ines.wallet)]).to eq([7_500, 2_500])
      expect(incoming(maya)).to be_empty
      entry = Wallet.activity(db, wallet_id: maya.wallet).entries.first
      expect(entry).to have_attributes(kind: :transfer_sent, note: "Dinner", money_request_id: id, counterparty_email: ines.email)
      expect(described_class.find!(db, id, viewer_id: maya.id)).to include(status: "PAID", known: true)
    end

    it "leaves the request open when the balance or the limits say no" do
      poor = person(balance: 100)
      new = person(balance: 0, verified: false)
      id = ask({ poor => 500, new => 500 })
      expect { pay(request_id(id, poor), poor) }.to raise_error(Ledger::InsufficientFunds)
      expect { pay(request_id(id, new), new) }.to raise_error(Identity::LimitExceeded, /name and country/)
      expect(statuses(id).values).to eq(%w[OPEN OPEN])
      Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: poor.wallet, amount: usd(400))
      expect(pay(request_id(id, poor), poor)).to include("transfer_id")
    end

    it "is only for the person asked" do
      id = request_id(ask({ maya => 500 }))
      expect { pay(id, theo) }.to raise_error(described_class::NotFound)
      expect { pay(id, ines) }.to raise_error(described_class::NotFound)
      expect(incoming(theo)).to be_empty
    end

    it "refuses once declined, taken back or expired" do
      declined, taken_back, expired = Array.new(3) { ask({ maya => 500 }) }
      described_class.decline(db, request_id: request_id(declined))
      described_class.close(db, requester_id: ines.id, ask_id: taken_back)
      age(request_id(expired), :expires_at, "1 second")
      expect { pay(request_id(declined), maya) }.to raise_error(described_class::Closed, /declined/)
      expect { pay(request_id(taken_back), maya) }.to raise_error(described_class::Closed, /taken back/)
      expect { pay(request_id(expired), maya) }.to raise_error(described_class::Closed, /expired/)
      expect(shares(expired).first).to include(status: "EXPIRED", remind_from: nil)
      expect(incoming(maya)).to be_empty
      expect(balance_of(maya.wallet)).to eq(10_000)
    end

    it "waits for someone who has no account yet" do
      email = "new-#{SecureRandom.hex(4)}@example.com"
      id = request_id(ask({ email => 700 }))
      expect(described_class.find!(db, id)).to include(for_viewer: false, payer_hint: "ne•••@example.com")
      newcomer = person(balance: 1_000, email:)
      expect(incoming(newcomer).map { it[:id] }).to eq([id])
      expect(pay(id, newcomer)).to include("transfer_id")
    end

    it "pays once when tapped many times at once" do
      id = request_id(ask({ maya => 2_000 }))
      results = race(6) { pay(id, maya) }
      expect(results.map { it["transfer_id"] }.uniq.size).to eq(1)
      expect(balance_of(maya.wallet)).to eq(8_000)
    end

    it "either pays or is taken back when both happen at once" do
      6.times do
        id = ask({ maya => 100 })
        paid, = race(2) { |i| i.zero? ? pay(request_id(id), maya) : described_class.close(db, requester_id: ines.id, ask_id: id) }
        expect(statuses(id).values).to eq([paid.is_a?(Hash) ? "PAID" : "CANCELED"])
      end
      paid = db[described_class::REQUESTS].where(requester_id: ines.id, status: "PAID").count
      expect(balance_of(ines.wallet)).to eq(paid * 100)
    end
  end

  describe ".decline and blocking" do
    it "tells the asker once, and says no again quietly" do
      id = request_id(ask({ maya => 500 }))
      2.times { described_class.decline(db, request_id: id) }
      expect(events(id)).to eq(%w[wallet.request.created wallet.request.declined])
      pay(paid = request_id(ask({ maya => 500 })), maya)
      expect { described_class.decline(db, request_id: paid) }.to raise_error(described_class::Closed, /already paid/)
    end

    it "hides everything a blocked person asks for, without telling them" do
      ask({ maya => 500 })
      described_class.decline(db, request_id: request_id(first = ask({ maya => 600 })), block: true)
      later = ask({ maya => 700 })
      expect(incoming(maya)).to be_empty
      expect(statuses(first).values + statuses(later).values).to eq(%w[DECLINED OPEN])
      expect(described_class.blocked(db, buyer_id: maya.id)).to eq([{ requester_id: ines.id, email: ines.email }])

      described_class.unblock(db, buyer_id: maya.id, requester_id: ines.id)
      expect(incoming(maya).map { it[:amount] }).to eq([700])
    end
  end

  describe ".remind" do
    def remind(id, by: ines) = described_class.remind(db, request_id: id, requester_id: by.id)

    it "allows one a day, three in all" do
      id = request_id(ask({ maya => 500 }))
      expect { remind(id) }.to raise_error(described_class::ReminderTooSoon, /a day/)
      3.times do
        age(id, :created_at, "25 hours")
        age(id, :reminded_at, "25 hours") if db[described_class::REQUESTS].where(id:).get(:reminded_at)
        2.times { remind(id) } # the second is the same reminder again
      end
      age(id, :reminded_at, "25 hours")
      expect { remind(id) }.to raise_error(described_class::ReminderTooSoon, /all the reminders/)
      expect(events(id).tally["wallet.request.reminded"]).to eq(3)
    end

    it "is only for the asker, while the request is open" do
      id = request_id(ask_id = ask({ maya => 500 }))
      expect { remind(id, by: theo) }.to raise_error(described_class::NotFound)
      described_class.close(db, requester_id: ines.id, ask_id:, settled: true)
      expect { remind(id) }.to raise_error(described_class::Closed, /another way/)
    end
  end

  describe ".close" do
    it "closes one share or all that are open, and keeps what was paid" do
      id = ask({ maya => 500, theo => 500, "someone@example.com" => 500 })
      pay(request_id(id, maya), maya)
      described_class.close(db, requester_id: ines.id, ask_id: id, request_id: request_id(id, theo), settled: true)
      described_class.close(db, requester_id: ines.id, ask_id: id)
      expect(statuses(id)).to eq(maya.email => "PAID", theo.email => "SETTLED", "someone@example.com" => "CANCELED")
      expect { described_class.close(db, requester_id: theo.id, ask_id: id) }.to raise_error(described_class::NotFound)
    end
  end

  it "pages through what someone asked for" do
    ids = Array.new(3) { |i| ask({ maya => 100 + i }) }
    first, cursor = described_class.asks(db, requester_id: ines.id, limit: 2)
    rest, done = described_class.asks(db, requester_id: ines.id, limit: 2, cursor:)
    expect((first + rest).map { it[:id] }).to eq(ids.reverse)
    expect(done).to be_nil
    expect { described_class.asks(db, requester_id: ines.id, cursor: "x") }.to raise_error(described_class::InvalidRequest)
  end
end
