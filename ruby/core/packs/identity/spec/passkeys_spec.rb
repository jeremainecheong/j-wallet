# frozen_string_literal: true

require "forwardable"
require "webauthn"
require "webauthn/fake_client"

RSpec.describe Passkeys, :db do
  let(:origin) { "http://localhost:3000" }
  let(:phone) { WebAuthn::FakeClient.new(origin) }
  let(:buyer_id) { new_buyer }

  def new_buyer
    started = BuyerAccounts.start_sign_in(db, email: "passkey-#{SecureRandom.hex(6)}@example.com")
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"])["account"]["buyer_id"]
  end

  def options(started) = JSON.parse(started["options_json"])

  def add(buyer: buyer_id, client: phone, name: "iPhone", started: described_class.start_setup(db, buyer_id: buyer),
          verified: true)
    made = client.create(challenge: options(started)["challenge"], user_verified: verified)
    described_class.add(db, buyer_id: buyer, challenge_id: started["challenge_id"], credential_json: made.to_json, name:)
  end

  def answer(started, client: phone, verified: true, **)
    client.get(challenge: options(started)["challenge"], user_verified: verified, **).to_json
  end

  def verify(started, buyer: nil, credential_json: answer(started))
    described_class.verify(db, challenge_id: started["challenge_id"], credential_json:, buyer_id: buyer)
  end

  def mails(buyer) = db[Sequel[:integration][:emails]].where(owner: "buyer:#{buyer}").select_map(:template)

  it "adds a passkey, tells the buyer, and signs in with it without an email address" do
    added = add
    expect(added).to include("name" => "iPhone", "last_used_at" => nil)
    expect(mails(buyer_id)).to include("passkey_added")

    account = verify(described_class.start_sign_in(db))
    expect(account["buyer_id"]).to eq(buyer_id)
    expect(described_class.list(db, buyer_id:).first["last_used_at"]).to be_within(5).of(Time.now)
  end

  it "asks the device to check the person and to keep the passkey" do
    selection = options(described_class.start_setup(db, buyer_id:))["authenticatorSelection"]
    expect(selection).to include("userVerification" => "required", "residentKey" => "required")
    expect(options(described_class.start_sign_in(db))).to include("userVerification" => "required", "rpId" => "localhost")
  end

  it "refuses a device that did not check the person" do
    expect { add(verified: false) }.to raise_error(Passkeys::Refused)
    add
    started = described_class.start_sign_in(db)
    expect { verify(started, credential_json: answer(started, verified: false)) }.to raise_error(Passkeys::Refused)
  end

  it "refuses an answer made for another site" do
    lookalike = WebAuthn::FakeClient.new("https://jwallet.example.net")
    expect { add(client: lookalike) }.to raise_error(Passkeys::Refused)
  end

  it "takes each challenge once, right or wrong, and not late" do
    add
    started = described_class.start_sign_in(db)
    signed = answer(started)
    verify(started, credential_json: signed)
    expect { verify(started, credential_json: signed) }.to raise_error(Passkeys::Expired)

    wrong = described_class.start_sign_in(db)
    expect { verify(wrong, credential_json: "nonsense") }.to raise_error(Passkeys::Refused)
    expect { verify(wrong) }.to raise_error(Passkeys::Expired)

    late = described_class.start_sign_in(db)
    db[Passkeys::CHALLENGES].where(id: late["challenge_id"]).update(expires_at: Sequel.lit("now() - INTERVAL '1 second'"))
    expect { verify(late) }.to raise_error(Passkeys::Expired)
    expect { verify({ "challenge_id" => "nope", "options_json" => late["options_json"] }) }.to raise_error(Passkeys::Expired)
  end

  it "does not let one buyer's passkey open another buyer's wallet" do
    add
    other = new_buyer
    other_phone = WebAuthn::FakeClient.new(origin)
    add(buyer: other, client: other_phone)

    started = described_class.start_sign_in(db, buyer_id: other)
    expect(options(started)["allowCredentials"].length).to eq(1)
    expect { verify(started, buyer: other, credential_json: answer(started)) }.to raise_error(Passkeys::Refused)

    # Nor a challenge meant for one person be answered as somebody else, or as nobody in particular.
    started = described_class.start_sign_in(db, buyer_id: other)
    expect { verify(started) }.to raise_error(Passkeys::Expired)
    setup = described_class.start_setup(db, buyer_id: other)
    expect { add(started: setup) }.to raise_error(Passkeys::Expired)
  end

  it "refuses a copy whose counter went back" do
    id = add["id"]
    db[Passkeys::KEYS].where(id:).update(sign_count: 1_000)
    expect { verify(described_class.start_sign_in(db)) }.to raise_error(Passkeys::Refused)
  end

  it "stops at ten, and a removed one no longer works" do
    first = add
    rows = Array.new(9) do |i|
      { id: SecureRandom.uuid, buyer_id:, credential_id: SecureRandom.hex, public_key: "x", name: "Key #{i}" }
    end
    db[Passkeys::KEYS].multi_insert(rows)
    expect { add(client: WebAuthn::FakeClient.new(origin)) }.to raise_error(Passkeys::TooMany)

    left = described_class.remove(db, buyer_id:, id: first["id"])
    expect(left.length).to eq(9)
    expect(described_class.remove(db, buyer_id:, id: first["id"]).length).to eq(9)
    expect(mails(buyer_id).count("passkey_removed")).to eq(1)
    expect { verify(described_class.start_sign_in(db)) }.to raise_error(Passkeys::Refused)
  end

  it "has nothing for guests, who have no account" do
    guest = SecureRandom.uuid
    expect(described_class.list(db, buyer_id: guest)).to eq([])
    expect { described_class.start_setup(db, buyer_id: guest) }.to raise_error(BuyerAccounts::NotFound)
    expect { described_class.start_sign_in(db, buyer_id: guest) }.to raise_error(Passkeys::Refused)
  end
end
