# frozen_string_literal: true

require_relative "spec_helper"
require "jwallet/mailer/push/notifications"
require "jwallet/mailer/push/sender"

# A browser with its keys, able to read what it is sent (RFC 8291), written from the receiving side.
class PushTestPhone
  attr_reader :endpoint

  def initialize(host = "fcm.googleapis.com")
    @endpoint = "https://#{host}/fcm/send/#{SecureRandom.hex(16)}"
    @key = OpenSSL::PKey::EC.generate("prime256v1")
    @auth = SecureRandom.bytes(16)
  end

  def to_h = { endpoint:, p256dh: encode(own_point), auth: encode(@auth) }

  def read(body)
    salt = body.byteslice(0, 16)
    size = body.getbyte(20)
    sender_point = body.byteslice(21, size)
    sealed = body.byteslice((21 + size)..)
    point = OpenSSL::PKey::EC::Point.new(@key.group, OpenSSL::BN.new(sender_point, 2))
    ikm = hkdf(@key.dh_compute_key(point), @auth, "WebPush: info\0#{own_point}#{sender_point}".b, 32)
    cipher = OpenSSL::Cipher.new("aes-128-gcm").decrypt
    cipher.key = hkdf(ikm, salt, "Content-Encoding: aes128gcm\0", 16)
    cipher.iv = hkdf(ikm, salt, "Content-Encoding: nonce\0", 12)
    cipher.auth_tag = sealed.byteslice(-16, 16)
    JSON.parse((cipher.update(sealed.byteslice(0...-16)) + cipher.final).sub(/\x02\x00*\z/n, ""))
  end

  private

  def own_point = @key.public_key.to_octet_string(:uncompressed)
  def encode(bytes) = [bytes].pack("m0").tr("+/", "-_").delete("=")
  def hkdf(key, salt, info, length) = OpenSSL::KDF.hkdf(key, salt:, info:, length:, hash: "SHA256")
end

RSpec.describe Jwallet::Mailer::Push, :db do
  let(:buyer_id) { SecureRandom.uuid }
  let(:friend_id) { SecureRandom.uuid }
  let(:email) { "#{buyer_id[0, 8]}@example.com" }
  let(:friend_email) { "#{friend_id[0, 8]}@example.com" }
  let(:owner) { "buyer:#{buyer_id}" }
  let(:phone) { PushTestPhone.new }

  before do
    insert(:identity, :buyer_accounts, buyer_id:, email:)
    insert(:identity, :buyer_accounts, buyer_id: friend_id, email: friend_email)
  end

  def insert(schema, table, **row) = admin_db[Sequel[schema][table]].insert(row)
  def messages = db[described_class::Queue::TABLE].order(:created_at).all.map { it.merge(content: JSON.parse(it[:content])) }
  def devices = described_class::Devices

  # As core, which owns the devices; the mailer may only read them and let them go.
  def turn_on(device = phone, owner: self.owner, **)
    Jwallet::Shared::Db.transaction(admin_db) { devices.save(admin_db, owner:, **device.to_h, **) }
  end

  def event(type, created_at: Time.now, **payload)
    { "event_type" => type, "payload" => JSON.parse(JSON.generate(payload)), "created_at" => created_at.utc.iso8601 }
  end

  def notify(event) = described_class::Notifications.new(db).call(event)
  def sender = described_class::Sender.new(db:, config:)

  def ledger_row(table, **row) = SecureRandom.uuid.tap { insert(:ledger, table, id: it, **row) }

  def wallet(owner_id) = (@wallets ||= {})[owner_id] ||= new_wallet(owner_id)

  def new_wallet(owner_id)
    SecureRandom.uuid.tap do |id|
      account = ledger_row(:ledger_accounts, owner_type: "wallet", owner_id: id, purpose: "available", currency: "USD")
      insert(:wallet, :wallets, id:, owner_id:, currency: "USD", ledger_account_id: account)
    end
  end

  def transfer
    event("wallet.transfer.completed", transfer_id: SecureRandom.uuid, from_wallet_id: wallet(friend_id),
                                       to_wallet_id: wallet(buyer_id), amount_minor: 1_250, currency: "USD")
  end

  def shop(roles, mode: "LIVE")
    organisation_id = SecureRandom.uuid
    merchant_id = SecureRandom.uuid
    people = roles.to_h { [it, SecureRandom.uuid] }
    people.each { |role, id| insert(:accounts, :users, id:, email: "#{id[0, 8]}@example.com", name: role) }
    insert(:accounts, :organisations, id: organisation_id, name: "Kinfolk Coffee", created_by: people.values.first)
    insert(:onboarding, :merchants, id: merchant_id, name: "Kinfolk Coffee", organisation_id:, mode:)
    people.each { |role, user_id| insert(:accounts, :memberships, organisation_id:, user_id:, role:) }
    [merchant_id, people]
  end

  def sale(merchant_id)
    order_id = SecureRandom.uuid
    insert(:orders, :orders, id: order_id, merchant_id:, intent: "CAPTURE", amount: 2_500, currency: "USD",
                             status: "COMPLETED", merchant_reference: "Birthday cake for Ana", completed_at: Time.now)
    event("order.completed", merchant_id:, order: { id: order_id })
  end

  def ahead(merchant_id, order_id, **row)
    lines = [{ name: "Bun", price: 350, quantity: 2 }, { name: "Latte", price: 450, quantity: 1 }]
    SecureRandom.uuid.tap do |id|
      insert(:orders, :store_orders, id:, order_id:, merchant_id:, code: "code#{id[0, 6]}", number: "K47", customer: "Ines",
                                     lines: JSON.generate(lines), asap: true, pickup_at: Time.now, prep_minutes: 5, **row)
    end
  end

  describe "what a lock screen shows" do
    it "says money came in, but not how much or from whom" do
      turn_on
      expect(notify(transfer)).to eq(1)
      expect(messages.first[:content]).to eq("title" => "Money received", "body" => "It is in your balance.",
                                             "path" => "/wallet?view=activity", "tag" => messages.first[:dedupe_key])
    end

    it "gives amounts and names only to the device whose owner asked for them" do
      turn_on
      turn_on(PushTestPhone.new, show_details: true)
      notify(transfer)
      expect(messages.map { it[:content]["body"] }).to contain_exactly("It is in your balance.", "$12.50 from #{friend_email}")
    end

    it "never carries an order's own words, details or not" do
      merchant_id, people = shop(%w[OWNER])
      turn_on(owner: "user:#{people['OWNER']}", show_details: true)
      notify(sale(merchant_id))
      expect(messages.first[:content]).to include("title" => "New sale: $25.00", "body" => "Kinfolk Coffee")
      expect(messages.first[:content].to_s).not_to include("Ana")
    end

    it "keeps the device's address and keys encrypted" do
      turn_on
      row = db[devices::TABLE].first
      expect(row[:sealed].to_s).not_to include("fcm.googleapis.com")
      expect(devices.open(row)).to eq(phone.to_h.transform_keys(&:to_s))
    end
  end

  describe "who hears about what" do
    it "queues once per device, however often the event arrives" do
      turn_on
      event = transfer
      expect(Array.new(3) { notify(event) }).to eq([1, 0, 0])
    end

    it "tells the owner of a planned payment when it needs them" do
      turn_on
      about = { schedule_id: SecureRandom.uuid, wallet_id: wallet(buyer_id), due_on: "2027-01-01",
                amount_minor: 900, currency: "USD" }
      2.times { notify(event("wallet.schedule.short", free_minor: 10, **about)) }
      notify(event("wallet.schedule.missed", why: "Short", paused: false, **about))
      expect(messages.map { it[:content]["path"] }).to eq(["/wallet?view=planned"] * 2)
      expect(messages.last[:content]["title"]).to eq("A planned payment did not go through")
    end

    it "leaves out a kind that was turned off" do
      turn_on
      described_class::Choices.set(admin_db, owner, "transfers", false)
      expect(notify(transfer)).to eq(0)
      expect(described_class::Choices.list(db, owner).to_h { it.values_at(:category, :enabled) })
        .to eq("transfers" => false, "requests" => true, "refunds" => true, "pickups" => true, "shops" => true)
    end

    it "refuses a kind the owner cannot have" do
      expect { described_class::Choices.set(admin_db, owner, "sales", true) }.to raise_error(described_class::InvalidRequest)
    end

    it "does not tell a cashier what the shop sells, nor a developer about payouts" do
      merchant_id, people = shop(%w[OWNER DEVELOPER CASHIER])
      people.each_value { turn_on(PushTestPhone.new, owner: "user:#{it}") }
      expect(notify(sale(merchant_id))).to eq(2)
      payout = event("payout.paid", merchant_id:, payout_id: SecureRandom.uuid, amount_minor: 900, currency: "USD")
      expect(notify(payout)).to eq(1)
    end

    it "tells everyone who makes them about an order placed ahead, instead of a sale" do
      merchant_id, people = shop(%w[OWNER CASHIER])
      people.each_value { turn_on(PushTestPhone.new, owner: "user:#{it}", show_details: true) }
      paid = sale(merchant_id)
      ahead(merchant_id, paid["payload"]["order"]["id"])
      expect(notify(paid)).to eq(2)
      expect(messages.first[:content]).to include("title" => "New online order K47", "body" => "2 Bun, Latte",
                                                  "path" => "/till/orders")
    end

    it "tells nobody at another location about an order placed ahead" do
      merchant_id, people = shop(%w[OWNER MANAGER CASHIER])
      people.each_value { turn_on(PushTestPhone.new, owner: "user:#{it}") }
      paid = sale(merchant_id)
      harbour = SecureRandom.uuid
      insert(:onboarding, :locations, id: harbour, merchant_id:, name: "Harbour", address: "")
      order = paid["payload"]["order"]["id"]
      admin_db[Sequel[:orders][:orders]].where(id: order).update(location_id: harbour)
      ahead(merchant_id, order)
      { "MANAGER" => harbour, "CASHIER" => SecureRandom.uuid }.each do |role, location|
        admin_db[Sequel[:accounts][:memberships]].where(user_id: people[role])
                                                 .update(location_ids: Sequel.cast(JSON.generate([location]), :jsonb))
      end
      expect(notify(paid)).to eq(2)
    end

    it "tells the customer it is ready, unless staff took that back" do
      turn_on
      merchant_id, = shop(%w[OWNER])
      id = ahead(merchant_id, sale(merchant_id)["payload"]["order"]["id"], stage: "READY", buyer_id:)
      expect(notify(event("store_order.ready", store_order_id: id))).to eq(1)
      expect(messages.first[:content]).to include("title" => "Your order is ready", "path" => "/o/code#{id[0, 6]}")
      admin_db[Sequel[:orders][:store_orders]].where(id:).update(stage: "PREPARING")
      expect(notify(event("store_order.ready", store_order_id: id))).to eq(0)
      expect(notify(event("store_order.cancelled", store_order_id: id))).to eq(1)
    end

    it "says so when a sale moved no real money" do
      merchant_id, people = shop(%w[OWNER], mode: "TEST")
      turn_on(owner: "user:#{people['OWNER']}")
      notify(sale(merchant_id))
      expect(messages.first[:content]["body"]).to eq("Kinfolk Coffee, test mode")
    end

    it "drops old news" do
      merchant_id, people = shop(%w[OWNER])
      turn_on(owner: "user:#{people['OWNER']}")
      expect(notify(sale(merchant_id).merge("created_at" => (Time.now - (5 * 3600)).iso8601))).to eq(0)
    end

    it "ignores events nobody is told about" do
      expect(notify(event("payment.failed", id: "1"))).to eq(0)
    end
  end

  describe "requests" do
    def request(status: "OPEN")
      ask_id = SecureRandom.uuid
      SecureRandom.uuid.tap do |id|
        insert(:wallet, :asks, id: ask_id, requester_id: friend_id, total: 800, currency: "USD", note: "Pizza")
        insert(:wallet, :money_requests, id:, ask_id:, requester_id: friend_id, payer_email: email, amount: 800, currency: "USD",
                                         status:, expires_at: Time.now + 86_400,
                                         resolved_at: (Time.now unless status == "OPEN"))
      end
    end

    it "tells the person asked, without the note" do
      turn_on(show_details: true)
      id = request
      notify(event("wallet.request.created", request_id: id))
      expect(messages.first[:content]).to include("title" => "#{friend_email} asks for $8.00", "path" => "/requests/#{id}")
      expect(messages.first[:content].to_s).not_to include("Pizza")
    end

    it "stays quiet about someone they blocked, and about what was answered already" do
      turn_on
      expect(notify(event("wallet.request.created", request_id: request(status: "CANCELED")))).to eq(0)
      insert(:wallet, :request_blocks, email:, requester_id: friend_id)
      expect(notify(event("wallet.request.created", request_id: request))).to eq(0)
    end
  end

  describe "a device that changes hands" do
    it "stops for the last person, along with what was on its way to them" do
      turn_on
      notify(transfer)
      turn_on(owner: "buyer:#{friend_id}")
      expect(db[devices::TABLE].select_map(:owner)).to eq(["buyer:#{friend_id}"])
      expect(messages).to be_empty
    end

    it "is let go when someone else opens the app there" do
      turn_on
      expect(devices.seen(admin_db, owner:, endpoint: phone.endpoint)).to include(show_details: false)
      expect(devices.seen(admin_db, owner: "buyer:#{friend_id}", endpoint: phone.endpoint)).to be_nil
      expect(devices.seen(admin_db, owner:, endpoint: phone.endpoint)).to be_nil
    end

    it "keeps a wallet and a shop on one phone apart" do
      turn_on
      turn_on(owner: "user:#{SecureRandom.uuid}")
      devices.remove(admin_db, audience: "buyer", endpoint: phone.endpoint)
      expect(db[devices::TABLE].select_map(:audience)).to eq(["user"])
    end

    it "keeps the ten newest" do
      12.times { turn_on(PushTestPhone.new) }
      expect(db[devices::TABLE].where(owner:).count).to eq(10)
    end
  end

  describe "where we post" do
    it "takes the browsers' own push services only" do
      good = %w[https://fcm.googleapis.com/fcm/send/x https://web.push.apple.com/x https://updates.push.services.mozilla.com/wpush/v2/x
                https://wns2-by3p.notify.windows.com/w/?token=x]
      bad = %w[http://fcm.googleapis.com/x https://fcm.googleapis.com:8443/x https://fcm.googleapis.com.evil.example/x
               https://evilpush.apple.com.example/ https://u:p@fcm.googleapis.com/x https://localhost/x
               https://169.254.169.254/latest] +
            ["", "not a url", nil, "https://fcm.googleapis.com/#{'x' * 2000}"]
      expect(good).to all(satisfy { devices.service?(it) })
      expect(bad).to all(satisfy { !devices.service?(it) })
    end

    it "refuses keys of the wrong size" do
      expect { turn_on(auth: "AAAA") }.to raise_error(described_class::InvalidRequest, /auth/)
      expect { turn_on(p256dh: "AAAA") }.to raise_error(described_class::InvalidRequest, /p256dh/)
    end
  end

  describe "delivery" do
    before { turn_on(show_details: true) }

    it "sends what only that browser can read, signed as us" do
      notify(transfer)
      request = nil
      stub_request(:post, phone.endpoint).to_return { request = it and { status: 201 } }
      expect(sender.work_once).to eq(1)

      expect(phone.read(request.body)).to eq(
        "web_push" => 8030,
        "notification" => { "title" => "Money received", "body" => "$12.50 from #{friend_email}", "lang" => "en",
                            "tag" => messages.first[:dedupe_key], "navigate" => "http://localhost:3000/wallet?view=activity" }
      )
      expect(request.headers).to include("Content-Encoding" => "aes128gcm", "Urgency" => "high",
                                         "Ttl" => a_string_matching(/\A8\d{4}\z/))
      token, key = request.headers["Authorization"].match(/\Avapid t=(\S+), k=(\S+)\z/).captures
      expect(key).to eq(described_class::Key.public_key)
      claims, = JWT.decode(token, described_class::Key.pair, true, algorithm: "ES256")
      expect(claims).to include("aud" => "https://fcm.googleapis.com", "sub" => "http://localhost:3000")
      expect(messages.first).to include(status: "SENT", attempts: 1)
    end

    it "lets go of a browser that is gone, and of its queue" do
      notify(transfer)
      stub_request(:post, phone.endpoint).to_return(status: 410)
      sender.work_once
      expect(db[devices::TABLE].count).to eq(0)
      expect(messages).to be_empty
    end

    it "tries again when the push service is busy or out of reach" do
      notify(transfer)
      stub_request(:post, phone.endpoint).to_return(status: 429).then.to_timeout.then.to_return(status: 201)
      statuses = Array.new(3) do
        db[described_class::Queue::TABLE].update(next_attempt_at: Time.now - 1)
        sender.work_once
        messages.first[:status]
      end
      expect(statuses).to eq(%w[PENDING PENDING SENT])
    end

    it "does not repeat what the push service will never take" do
      notify(transfer)
      stub_request(:post, phone.endpoint).to_return(status: 403)
      sender.work_once
      expect(messages.first).to include(status: "FAILED", last_error: "Refused: the push service answered 403")
      expect(db[devices::TABLE].count).to eq(1)
    end

    it "never writes the device's address to the log or the queue" do
      notify(transfer)
      stub_request(:post, phone.endpoint).to_raise(SocketError.new("no route"))
      log = StringIO.new
      described_class::Sender.new(db:, config:, logger: Logger.new(log)).work_once
      expect(log.string + messages.to_s).not_to include(phone.endpoint.split("/").last)
    end

    it "sends each once from many senders" do
      25.times { notify(transfer) }
      stub_request(:post, phone.endpoint).to_return(status: 201)
      Array.new(4) do
        Thread.new do
          sender.work_once while db[described_class::Queue::TABLE].where(attempts: 0).any?
        end
      end.each(&:join)
      expect(a_request(:post, phone.endpoint)).to have_been_made.times(25)
    end

    it "drops what is too old to matter" do
      notify(transfer)
      db[described_class::Queue::TABLE].update(expires_at: Time.now - 1)
      sender.work_once
      expect(messages.first[:status]).to eq("EXPIRED")
    end
  end

  it "makes the same key from the same secret, and another from another" do
    keys = ["a" * 32, "b" * 32, "a" * 32].map { described_class::Key.send(:derive, it).to_der }
    expect([keys.first == keys.last, keys.uniq.size]).to eq([true, 2])
    expect(described_class::Key.public_key.length).to eq(87)
  end
end
