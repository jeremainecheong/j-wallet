# frozen_string_literal: true

require_relative "support"

RSpec.describe Accounts::Sessions, :db do
  let(:user) { new_user }
  let(:organisation) { new_organisation(owner: user) }

  def open_session(for_user = user)
    Jwallet::Shared::Db.transaction(db) { described_class.create!(db, user_id: for_user, user_agent: "Firefox") }
  end

  def access(token, merchant_id) = described_class.authenticate(db, token:, merchant_id:)["access"]

  it "says what the user may do for a merchant" do
    token = open_session["token"]
    expect(described_class.authenticate(db, token:)).to include("access" => nil, "user" => include("id" => user))
    expect(access(token, organisation["test_merchant_id"]))
      .to include("role" => "OWNER", "mode" => "TEST", "organisation_id" => organisation["id"],
                  "permissions" => include("team.manage"))
  end

  it "hides merchants of other organisations, and malformed ids" do
    token = open_session["token"]
    [new_organisation["test_merchant_id"], new_merchant, "nope"].each do |id|
      expect { access(token, id) }.to raise_error(Accounts::NotFound)
    end
  end

  it "stops at once when the member is removed or the session is revoked" do
    member = join(organisation, "SUPPORT")
    session = open_session(member)
    merchant_id = organisation["test_merchant_id"]
    expect(access(session["token"], merchant_id)["permissions"])
      .to eq(%w[business.view till.sell payments.manage customers.manage])

    Accounts::Members.remove(db, **actor(organisation, user), member_id: member)
    expect { access(session["token"], merchant_id) }.to raise_error(Accounts::NotFound)

    described_class.revoke(db, user_id: member, session_id: session["session_id"])
    expect { described_class.authenticate(db, token: session["token"]) }.to raise_error(Accounts::Unauthenticated)
  end

  it "ends expired and idle sessions" do
    [{ expires_at: Time.now - 1 }, { last_seen_at: Time.now - described_class::IDLE_TTL - 60 }].each do |change|
      session = open_session
      db[described_class::TABLE].where(id: session["session_id"]).update(change)
      expect { described_class.authenticate(db, token: session["token"]) }.to raise_error(Accounts::Unauthenticated)
    end
  end

  it "keeps a used session alive" do
    session = open_session
    row = db[described_class::TABLE].where(id: session["session_id"])
    row.update(last_seen_at: Time.now - 3600)
    described_class.authenticate(db, token: session["token"])
    expect(row.get(:last_seen_at)).to be_within(60).of(Time.now)
  end

  it "lists a user's own sessions and never ends someone else's" do
    session = open_session
    other = open_session(new_user)
    expect(described_class.list(db, user_id: user)).to contain_exactly(
      include("id" => session["session_id"], "user_agent" => "Firefox")
    )
    described_class.revoke(db, user_id: user, session_id: other["session_id"])
    expect(described_class.authenticate(db, token: other["token"])).to include("session_id" => other["session_id"])
    described_class.revoke(db, user_id: user)
    expect(described_class.list(db, user_id: user)).to be_empty
  end

  it "makes a suspended merchant read-only and keeps live mode shut" do
    token = open_session["token"]
    expect { access(token, organisation["live_merchant_id"]) }.to raise_error(Accounts::NotFound)
    db[Merchants::TABLE].where(id: organisation["test_merchant_id"]).update(status: "SUSPENDED")
    expect(access(token, organisation["test_merchant_id"])["permissions"]).to eq(%w[business.view])
    cashier = open_session(join(organisation, "CASHIER"))["token"]
    expect(access(cashier, organisation["test_merchant_id"])["permissions"]).to be_empty
  end

  it "refuses anything that is not a session token" do
    [nil, "", "ses_nope", "sk_test_x"].each do |token|
      expect { described_class.authenticate(db, token:) }.to raise_error(Accounts::Unauthenticated)
    end
  end
end
