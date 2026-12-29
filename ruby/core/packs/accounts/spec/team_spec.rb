# frozen_string_literal: true

require_relative "support"

RSpec.describe Accounts, :db do
  let(:owner) { new_user }
  let(:organisation) { new_organisation(owner:) }
  let(:as_owner) { actor(organisation, owner) }

  describe Accounts::Organisations do
    it "creates one organisation per key, with a merchant for each mode" do
      user = new_user
      first = described_class.create(db, user_id: user, key: "signup", name: "  Corner \n Bakery ")
      expect(described_class.create(db, user_id: user, key: "signup", name: "Corner Bakery")).to eq(first)
      expect(first).to include("name" => "Corner Bakery", "role" => "OWNER", "live_open" => false)
      merchants = db[Merchants::TABLE].where(organisation_id: first["id"]).select_hash(:mode, %i[id name fee_bps])
      expect(merchants).to eq("TEST" => [first["test_merchant_id"], "Corner Bakery", 330],
                              "LIVE" => [first["live_merchant_id"], "Corner Bakery", 330])
    end

    it "renames the merchants buyers see too" do
      described_class.rename(db, **as_owner, name: "New Name")
      expect(db[Merchants::TABLE].where(organisation_id: organisation["id"]).select_map(:name)).to eq(["New Name"] * 2)
    end
  end

  describe Accounts::Members do
    def change(who, member, role) = described_class.change_role(db, **who, member_id: member, role:)
    def remove(who, member) = described_class.remove(db, **who, member_id: member)

    it "lets owners and admins manage the team, and nobody else" do
      target = join(organisation, "VIEWER")
      %w[DEVELOPER SUPPORT VIEWER CASHIER].each do |role|
        who = actor(organisation, join(organisation, role))
        expect { change(who, target, "ADMIN") }.to raise_error(Accounts::NotAllowed)
        expect { remove(who, target) }.to raise_error(Accounts::NotAllowed)
      end
      change(actor(organisation, join(organisation, "ADMIN")), target, "SUPPORT")
      expect(roles_in(organisation)[target]).to eq("SUPPORT")
    end

    it "shows cashiers neither the team nor its invites" do
      who = actor(organisation, join(organisation, "CASHIER"))
      expect { described_class.list(db, **who) }.to raise_error(Accounts::NotAllowed)
      expect { Accounts::Invites.list(db, **who) }.to raise_error(Accounts::NotAllowed)
    end

    it "keeps admins from making, changing or removing owners" do
      admin = join(organisation, "ADMIN")
      who = actor(organisation, admin)
      expect { change(who, admin, "OWNER") }.to raise_error(Accounts::NotAllowed)
      expect { change(who, owner, "VIEWER") }.to raise_error(Accounts::NotAllowed)
      expect { remove(who, owner) }.to raise_error(Accounts::NotAllowed)
    end

    it "lets anyone leave but always keeps an owner" do
      viewer = join(organisation, "VIEWER")
      remove(actor(organisation, viewer), viewer)
      expect(roles_in(organisation)).to eq(owner => "OWNER")
      expect { remove(as_owner, owner) }.to raise_error(Accounts::Conflict)
      expect { change(as_owner, owner, "ADMIN") }.to raise_error(Accounts::Conflict)
    end

    it "keeps an owner when two owners remove each other at once" do
      5.times do
        other_org = new_organisation
        owners = [roles_in(other_org).keys.first, join(other_org, "OWNER")]
        race(2) { |i| remove(actor(other_org, owners[i]), owners[1 - i]) }
        expect(roles_in(other_org).values).to eq(["OWNER"])
      end
    end

    it "hides other organisations" do
      stranger = actor(organisation, new_user)
      expect { described_class.list(db, **stranger) }.to raise_error(Accounts::NotFound)
      expect { remove(stranger, owner) }.to raise_error(Accounts::NotFound)
      expect { remove(as_owner, new_user) }.to raise_error(Accounts::NotFound)
    end
  end

  describe Accounts::Invites do
    let(:email) { new_email }

    def invite(role: "DEVELOPER", who: as_owner) = described_class.create(db, **who, email:, role:)

    it "adds the invited person once they sign in with that address" do
      created = invite
      expect(described_class.preview(db, token: created["token"]))
        .to include("id" => created["id"], "organisation" => "Spec Bakery", "email" => email, "role" => "DEVELOPER")
      user = new_user(email:)
      expect(Accounts::Users.profile(db, user_id: user)["invites"].map { it["id"] }).to eq([created["id"]])

      joined = described_class.accept(db, user_id: user, invite_id: created["id"])
      expect(joined).to include("id" => organisation["id"], "role" => "DEVELOPER")
      expect { described_class.accept(db, user_id: user, invite_id: created["id"]) }.to raise_error(Accounts::NotFound)
      expect { invite }.to raise_error(Accounts::Conflict)
    end

    it "refuses anyone else, even with the link" do
      expect { described_class.accept(db, user_id: new_user, invite_id: invite["id"]) }.to raise_error(Accounts::NotFound)
    end

    it "emails the invite" do
      mail = db[Jwallet::Mailer::Queue::TABLE].where(dedupe_key: "team_invite/#{invite['id']}").first
      expect(mail).to include(recipient: email, template: "team_invite")
    end

    it "replaces the earlier invite when sent again" do
      first = invite
      second = invite(role: "VIEWER")
      expect { described_class.preview(db, token: first["token"]) }.to raise_error(Accounts::NotFound)
      expect(described_class.list(db, **as_owner).map { it["id"] }).to eq([second["id"]])
    end

    it "stops working once withdrawn or expired" do
      withdrawn = invite
      described_class.revoke(db, **as_owner, invite_id: withdrawn["id"])
      expired = invite
      db[Accounts::INVITES].where(id: expired["id"]).update(expires_at: Time.now - 1)
      user = new_user(email:)
      [withdrawn, expired].each do |old|
        expect { described_class.preview(db, token: old["token"]) }.to raise_error(Accounts::NotFound)
        expect { described_class.accept(db, user_id: user, invite_id: old["id"]) }.to raise_error(Accounts::NotFound)
      end
    end

    it "limits who may invite, whom, and how often" do
      allow(Billing).to receive(:require_within_limit!)
      expect { invite(who: actor(organisation, join(organisation, "SUPPORT"))) }.to raise_error(Accounts::NotAllowed)
      expect { invite(role: "OWNER", who: actor(organisation, join(organisation, "ADMIN"))) }.to raise_error(Accounts::NotAllowed)
      expect { invite(role: "SUPERUSER") }.to raise_error(Accounts::InvalidRequest)
      stub_const("Accounts::Invites::MAX_PER_DAY", 1)
      invite
      expect { invite }.to raise_error(Accounts::RateLimited)
    end

    it "does not let one organisation withdraw another's invite" do
      created = invite
      stranger = new_user
      expect { described_class.revoke(db, **actor(new_organisation(owner: stranger), stranger), invite_id: created["id"]) }
        .to raise_error(Accounts::NotFound)
    end
  end

  describe Accounts::Audit do
    it "pages through what happened, newest first, for owners and admins only" do
      viewer = join(organisation, "VIEWER")
      Accounts::Members.change_role(db, **as_owner, member_id: viewer, role: "SUPPORT")
      described_class.record(db, **actor(organisation, viewer), action: "refund.created", target: "order-1",
                                                                detail: { amount: 5 })

      latest, more = described_class.list(db, **as_owner, limit: 1)
      expect(latest).to contain_exactly(include("action" => "refund.created", "target" => "order-1"))
      expect(more).to be(true)
      rest, more = described_class.list(db, **as_owner, before: latest.first["id"])
      expect(rest.map { it["action"] }).to eq(%w[member.role_changed organisation.created])
      expect(more).to be(false)
      expect { described_class.list(db, **actor(organisation, viewer)) }.to raise_error(Accounts::NotAllowed)
    end

    it "cannot be rewritten by core" do
      expect { db[described_class::TABLE].where(organisation_id: organisation["id"]).delete }.to raise_error(Sequel::DatabaseError)
    end
  end

  it "finds the people to tell about a merchant's money" do
    join(organisation, "VIEWER")
    admin = join(organisation, "ADMIN")
    expected = [owner, admin].map { Accounts::Users.find!(db, it)["email"] }
    expect(described_class.notification_emails(db, merchant_id: organisation["live_merchant_id"])).to match_array(expected)
    expect(described_class.notification_emails(db, merchant_id: new_merchant)).to be_empty
  end
end
