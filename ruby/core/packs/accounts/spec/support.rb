# frozen_string_literal: true

require "securerandom"

# People and organisations for the team account specs.
module TeamHelpers
  def new_email = "spec-#{SecureRandom.hex(6)}@example.com"

  def new_user(email: new_email)
    Jwallet::Shared::Db.transaction(db) { Accounts::Users.find_or_create!(db, email:).first }.fetch("id")
  end

  def new_organisation(owner: new_user, name: "Spec Bakery")
    Accounts::Organisations.create(db, user_id: owner, key: SecureRandom.uuid, name:)
  end

  def join(organisation, role, user: new_user)
    Jwallet::Shared::Db.transaction(db) { Accounts::Members.add!(db, organisation_id: organisation["id"], user_id: user, role:) }
    user
  end

  def actor(organisation, user) = { user_id: user, organisation_id: organisation["id"] }

  def roles_in(organisation)
    db[Accounts::MEMBERSHIPS].where(organisation_id: organisation["id"]).select_hash(:user_id, :role)
  end
end

RSpec.configure { it.include TeamHelpers, :db }
