# frozen_string_literal: true

RSpec.describe BuyerAccounts, :db do
  def email = "buyer-#{SecureRandom.hex(6)}@example.com"

  def wrong(code) = format("%06d", (code.to_i + 1) % 1_000_000)

  it "creates an account on first sign-in and finds it again on the next" do
    address = email
    first = described_class.start_sign_in(db, email: "  #{address.upcase} ")
    expect(first.keys).to contain_exactly("sign_in_id", "code", "expires_at")
    expect(first["code"]).to match(/\A\d{6}\z/)

    signed_in = described_class.verify_sign_in(db, sign_in_id: first["sign_in_id"], code: first["code"])
    expect(signed_in["created"]).to be(true)
    expect(signed_in["account"]["email"]).to eq(address)

    second = described_class.start_sign_in(db, email: address)
    expect(second.keys).to eq(first.keys) # nothing says the address now has an account
    again = described_class.verify_sign_in(db, sign_in_id: second["sign_in_id"], code: second["code"])
    expect(again).to include("created" => false)
    expect(again["account"]["buyer_id"]).to eq(signed_in["account"]["buyer_id"])
    expect(described_class.find!(db, again["account"]["buyer_id"])["email"]).to eq(address)
  end

  it "mails somebody whose account was opened in another browser, and only then" do
    address = email
    mails = lambda do |device|
      Risk.with_origin(Risk::Origin.new(address: nil, device:)) do
        started = described_class.start_sign_in(db, email: address)
        described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"])
      end
      db[Sequel[:integration][:emails]].where(recipient: address, template: "new_browser").count
    end
    expect([mails["phone"], mails["phone"], mails[nil], mails["laptop"], mails["phone"]]).to eq([0, 0, 0, 1, 1])
  end

  it "finds an account by email in any case, and only one that exists" do
    address = email
    started = described_class.start_sign_in(db, email: address)
    buyer_id = described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"])["account"]["buyer_id"]

    expect(described_class.find_by_email!(db, " #{address.upcase} ")["buyer_id"]).to eq(buyer_id)
    expect { described_class.find_by_email!(db, email) }.to raise_error(BuyerAccounts::NotFound)
    expect { described_class.find_by_email!(db, "not-an-email") }.to raise_error(BuyerAccounts::InvalidRequest)
  end

  it "records a sign-out of every device" do
    started = described_class.start_sign_in(db, email:)
    buyer_id = described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"])["account"]["buyer_id"]
    expect(described_class.find!(db, buyer_id)["sessions_valid_after"]).to be_nil

    signed_out = described_class.sign_out_everywhere!(db, buyer_id)
    expect(signed_out["sessions_valid_after"]).to be_within(5).of(Time.now)
    expect { described_class.sign_out_everywhere!(db, SecureRandom.uuid) }.to raise_error(BuyerAccounts::NotFound)
  end

  it "stores only a hash of the code" do
    started = described_class.start_sign_in(db, email:)
    stored = db[BuyerAccounts::CODES].where(id: started["sign_in_id"]).get(:code_hash).to_s
    expect(stored).not_to include(started["code"])
    expect(stored.bytesize).to eq(32)
  end

  it "rejects malformed addresses" do
    ["", "no-at-sign", "a@b", "a b@example.com", "#{'x' * 250}@example.com"].each do |bad|
      expect { described_class.start_sign_in(db, email: bad) }.to raise_error(BuyerAccounts::InvalidRequest)
    end
  end

  it "counts wrong guesses and burns the code after five" do
    started = described_class.start_sign_in(db, email:)
    4.times do |i|
      expect { described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: wrong(started["code"])) }
        .to raise_error(BuyerAccounts::CodeInvalid) { |e| expect(e.attempts_left).to eq(4 - i) }
    end
    expect { described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: wrong(started["code"])) }
      .to raise_error(BuyerAccounts::CodeExpired)
    # Even the right code is refused now.
    expect { described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]) }
      .to raise_error(BuyerAccounts::CodeExpired)
  end

  it "uses a code once and retires older codes for the address" do
    address = email
    older = described_class.start_sign_in(db, email: address)
    newer = described_class.start_sign_in(db, email: address)
    described_class.verify_sign_in(db, sign_in_id: newer["sign_in_id"], code: newer["code"])

    expect { described_class.verify_sign_in(db, sign_in_id: newer["sign_in_id"], code: newer["code"]) }
      .to raise_error(BuyerAccounts::CodeExpired)
    expect { described_class.verify_sign_in(db, sign_in_id: older["sign_in_id"], code: older["code"]) }
      .to raise_error(BuyerAccounts::CodeExpired)
  end

  it "refuses an expired code" do
    started = described_class.start_sign_in(db, email:)
    db[BuyerAccounts::CODES].where(id: started["sign_in_id"]).update(expires_at: Sequel.lit("now() - INTERVAL '1 second'"))
    expect { described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]) }
      .to raise_error(BuyerAccounts::CodeExpired)
  end

  it "refuses unknown ids and malformed codes without touching the database" do
    expect { described_class.verify_sign_in(db, sign_in_id: "nope", code: "123456") }.to raise_error(BuyerAccounts::CodeExpired)
    expect { described_class.verify_sign_in(db, sign_in_id: SecureRandom.uuid, code: "123456") }
      .to raise_error(BuyerAccounts::CodeExpired)
    expect { described_class.verify_sign_in(db, sign_in_id: SecureRandom.uuid, code: "12345a") }
      .to raise_error(BuyerAccounts::CodeInvalid)
  end

  it "limits codes per address" do
    address = email
    5.times { described_class.start_sign_in(db, email: address) }
    expect { described_class.start_sign_in(db, email: address) }.to raise_error(BuyerAccounts::TooManyCodes)
  end

  it "stops sending codes to an address after a day's worth of wrong guesses" do
    address = email
    4.times do
      started = described_class.start_sign_in(db, email: address)
      5.times do
        described_class.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: wrong(started["code"]))
      rescue BuyerAccounts::CodeInvalid, BuyerAccounts::CodeExpired
        nil
      end
    end
    expect { described_class.start_sign_in(db, email: address) }
      .to raise_error(BuyerAccounts::TooManyCodes, /tomorrow/)
    # Another address is not affected.
    expect(described_class.start_sign_in(db, email:)["code"]).to match(/\A\d{6}\z/)
  end

  it "gives one account when two codes for a new address are verified at once" do
    address = email
    codes = Array.new(2) { described_class.start_sign_in(db, email: address) }
    results = race(2) { |i| described_class.verify_sign_in(db, sign_in_id: codes[i]["sign_in_id"], code: codes[i]["code"]) }
    accounts = results.grep(Hash).map { |r| r["account"]["buyer_id"] }
    expect(accounts).not_to be_empty
    expect(accounts.uniq.size).to eq(1)
    expect(db[BuyerAccounts::ACCOUNTS].where(email: address).count).to eq(1)
  end
end
