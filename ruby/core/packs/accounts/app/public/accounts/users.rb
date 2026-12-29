# frozen_string_literal: true

require "securerandom"

module Accounts
  module Users
    module_function

    # For a caller that has already proved the address belongs to the person.
    # Returns [user, created]. Runs in the caller's transaction.
    def find_or_create!(db, email:, name: "")
      Jwallet::Shared::Db.require_transaction!(db)
      email = Accounts.normalize_email(email)
      id = SecureRandom.uuid
      db[USERS].insert_conflict(target: :email).insert(id:, email:, name:)
      row = db[USERS].where(email:).first
      [view(row), row[:id] == id]
    end

    def rename(db, user_id:, name:)
      name = Accounts.normalize_name(name, "your name")
      db[USERS].where(id: user_id).update(name:) == 1 or raise NotFound, "user not found"
      find!(db, user_id)
    end

    def find!(db, user_id)
      row = db[USERS].where(id: user_id).first if Jwallet::Shared::Ids.uuid?(user_id)
      row ? view(row) : raise(NotFound, "user not found")
    end

    # User id => name, for showing who did something.
    def names(db, ids) = ids.empty? ? {} : db[USERS].where(id: ids).select_hash(:id, :name)

    # Everything the dashboard needs around a page, in one call: the user,
    # their organisations with role and merchants, and invites to answer.
    def profile(db, user_id:)
      user = find!(db, user_id)
      { "user" => user, "organisations" => Organisations.for_user(db, user_id:),
        "invites" => Invites.open_for(db, email: user["email"]) }
    end

    def view(row) = { "id" => row[:id], "email" => row[:email], "name" => row[:name], "created_at" => row[:created_at] }
    private_class_method :view
  end
end
