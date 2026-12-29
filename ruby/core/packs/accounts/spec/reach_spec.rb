# frozen_string_literal: true

require_relative "support"

# Managers and cashiers who are kept to some locations.
RSpec.describe Accounts::Reach, :db do
  let(:owner) { new_user }
  let(:organisation) { new_organisation(owner:) }
  let(:as_owner) { actor(organisation, owner) }
  let(:merchant) { organisation["test_merchant_id"] }
  let(:harbour) { open("Harbour") }
  let(:member) { join(organisation, "VIEWER") }

  def open(name) = Locations.save(db, merchant_id: merchant, name:)[:id]

  def change(role, location_ids)
    Accounts::Members.change_role(db, **as_owner, member_id: member, role:, location_ids:)
  end

  def access
    token = Jwallet::Shared::Db.transaction(db) { Accounts::Sessions.create!(db, user_id: member) }["token"]
    Accounts::Sessions.authenticate(db, token:, merchant_id: merchant)["access"]
  end

  def seen_by_member = Accounts::Organisations.find!(db, user_id: member, organisation_id: organisation["id"])

  it "keeps a manager to a location, wherever their access is read" do
    change("MANAGER", [harbour])
    expect(access).to include("role" => "MANAGER", "location_ids" => [harbour], "permissions" => %w[till.sell location.run])
    expect(seen_by_member["location_ids"]).to eq([harbour])
    expect(Accounts::Members.list(db, **as_owner).to_h { it.values_at("user_id", "location_ids") })
      .to eq(owner => nil, member => [harbour])
  end

  it "does not open the other locations when theirs closes" do
    change("CASHIER", [harbour])
    Locations.close(db, merchant_id: merchant, id: harbour)
    expect(access["location_ids"]).to eq([harbour])
  end

  it "changes only where they work, and says so in the history" do
    mill = open("Mill Lane")
    change("MANAGER", [harbour])
    2.times { change("MANAGER", [mill, harbour]) }
    change("MANAGER", nil)
    expect(access["location_ids"]).to be_nil
    events, = Accounts::Audit.list(db, **as_owner)
    told = events.select { it["action"] == "member.locations_changed" }.map { JSON.parse(it["detail_json"])["locations"]&.sort }
    expect(told).to eq([nil, ["Harbour", "Mill Lane"]])
  end

  it "keeps no locations for someone who sees the whole business" do
    change("MANAGER", [harbour])
    change("SUPPORT", [harbour])
    expect(access["location_ids"]).to be_nil
  end

  it "takes only open locations of the business, and at least one" do
    closed = open("Old")
    Locations.close(db, merchant_id: merchant, id: closed)
    other = new_organisation
    theirs = Locations.save(db, merchant_id: other["test_merchant_id"], name: "Elsewhere")[:id]
    [[], [closed], [harbour, theirs], ["x"]].each do |ids|
      expect { change("MANAGER", ids) }.to raise_error(Accounts::InvalidRequest)
    end
  end

  it "carries the locations from the invite to the member" do
    email = new_email
    invite = Accounts::Invites.create(db, **as_owner, email:, role: "CASHIER", location_ids: [harbour])
    expect(Accounts::Invites.list(db, **as_owner).first["location_ids"]).to eq([harbour])
    joined = Accounts::Invites.accept(db, user_id: new_user(email:), invite_id: invite["id"])
    expect(joined["location_ids"]).to eq([harbour])
  end
end
