# frozen_string_literal: true

require_relative "support"

RSpec.describe Accounts::ApiKeys, :db do
  let(:owner) { new_user }
  let(:organisation) { new_organisation(owner:) }
  let(:test) { { **actor(organisation, owner), merchant_id: organisation["test_merchant_id"] } }
  let(:live) { { **test, merchant_id: organisation["live_merchant_id"] } }

  def works?(secret)
    Merchants.authenticate(db, secret:)
  rescue Merchants::Unauthenticated
    nil
  end

  def with_live_mode
    ENV["JWALLET_LIVE_MODE"] = "1"
    yield
  ensure
    ENV.delete("JWALLET_LIVE_MODE")
  end

  it "creates named keys that show their use but not their secret" do
    key = described_class.create(db, **test, name: "Server")
    expect(described_class.list(db, **test)).to contain_exactly(include("name" => "Server", "last_used_at" => nil))
    expect(works?(key["secret"])).to include("merchant_id" => organisation["test_merchant_id"], "mode" => "TEST")
    listed = described_class.list(db, **test).first
    expect(listed["last_used_at"]).to be_within(60).of(Time.now)
    expect(listed.values).not_to include(key["secret"])
  end

  it "keeps test and live keys apart, and live shut until it opens" do
    expect { described_class.create(db, **live, name: "Live") }.to raise_error(Merchants::LiveModeClosed)
    secret = with_live_mode do
      key = described_class.create(db, **live, name: "Live")
      expect(key["secret"]).to start_with("sk_live_")
      expect(works?(key["secret"])).to include("merchant_id" => organisation["live_merchant_id"], "mode" => "LIVE")
      key["secret"]
    end
    expect(works?(secret)).to be_nil
    expect(described_class.list(db, **test)).to be_empty
  end

  it "rolls a key, letting the old one work for the time chosen" do
    old = described_class.create(db, **test, name: "Server")
    new = described_class.roll(db, **test, api_key_id: old["api_key_id"], grace_seconds: 3600)
    expect(new["old_secret_sha256"]).to eq(Digest::SHA256.hexdigest(old["secret"]))
    expect([old, new].map { works?(it["secret"]) }).to all(be_truthy)
    expect(works?(old["secret"])["expires_at"]).to be_within(60).of(Time.now + 3600)
    expect { described_class.roll(db, **test, api_key_id: old["api_key_id"], grace_seconds: 0) }.to raise_error(Merchants::InvalidRequest)

    db[Merchants::API_KEYS].where(id: old["api_key_id"]).update(expires_at: Time.now - 1)
    expect(works?(old["secret"])).to be_nil
    expect(described_class.list(db, **test).map { it["name"] }).to eq(["Server"])
  end

  it "rolls at once when asked, and only once when raced" do
    key = described_class.create(db, **test, name: "Server")
    results = race(4) { described_class.roll(db, **test, api_key_id: key["api_key_id"], grace_seconds: 0) }
    expect(results.grep(Hash).length).to eq(1)
    expect(works?(key["secret"])).to be_nil
  end

  it "needs the developer permission" do
    key = described_class.create(db, **test, name: "Server")
    described_class.list(db, **test, user_id: join(organisation, "DEVELOPER"))
    %w[SUPPORT VIEWER].each do |role|
      who = { **test, user_id: join(organisation, role) }
      expect { described_class.list(db, **who) }.to raise_error(Accounts::NotAllowed)
      expect { described_class.create(db, **who, name: "x") }.to raise_error(Accounts::NotAllowed)
      expect { described_class.revoke(db, **who, api_key_id: key["api_key_id"]) }.to raise_error(Accounts::NotAllowed)
    end
  end

  it "never reaches another organisation's merchant or keys" do
    key = described_class.create(db, **test, name: "Server")
    stranger = new_user
    other = new_organisation(owner: stranger)
    mine = { **actor(other, stranger), merchant_id: other["test_merchant_id"] }
    theirs = { **mine, merchant_id: organisation["test_merchant_id"] }

    expect { described_class.list(db, **theirs) }.to raise_error(Accounts::NotFound)
    expect { described_class.create(db, **theirs, name: "x") }.to raise_error(Accounts::NotFound)
    expect { described_class.revoke(db, **mine, api_key_id: key["api_key_id"]) }.to raise_error(Merchants::NotFound)
    expect { described_class.roll(db, **mine, api_key_id: key["api_key_id"], grace_seconds: 0) }.to raise_error(Merchants::NotFound)
    expect(works?(key["secret"])).to be_truthy
  end

  it "caps the number of keys but can still roll at the cap" do
    stub_const("Merchants::MAX_ACTIVE_KEYS", 1)
    key = described_class.create(db, **test, name: "One")
    expect { described_class.create(db, **test, name: "Two") }.to raise_error(Merchants::TooManyKeys)
    expect(described_class.roll(db, **test, api_key_id: key["api_key_id"], grace_seconds: 3600)).to include("secret")
  end
end
