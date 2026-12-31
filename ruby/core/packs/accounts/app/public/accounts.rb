# frozen_string_literal: true

# Team accounts for the merchant dashboard. A user signs in with a one-time
# code and belongs to organisations; an organisation is the tenant and owns
# one TEST and one LIVE merchant.
#
# Every call that acts on an organisation takes the acting user and checks
# their role inside the same transaction as the change (Accounts::Access), so
# a removed member cannot finish an action that was already on its way.
module Accounts
  USERS = Sequel[:accounts][:users]
  ORGANISATIONS = Sequel[:accounts][:organisations]
  MEMBERSHIPS = Sequel[:accounts][:memberships]
  INVITES = Sequel[:accounts][:invites]

  EMAIL = /\A[^@\s]+@[^@\s.]+(\.[^@\s.]+)+\z/
  MAX_NAME = 100

  # code is the stable reason sent to clients.
  class Error < StandardError
    attr_reader :code

    def initialize(message, code: self.class::CODE)
      super(message)
      @code = code
    end
  end

  class InvalidRequest < Error; CODE = "parameter_invalid"; end
  # Also raised for organisations the user does not belong to, so ids cannot
  # be probed.
  class NotFound < Error; CODE = "resource_missing"; end
  class NotAllowed < Error; CODE = "permission_denied"; end
  # The request is valid but does not fit the current state.
  class Conflict < Error; CODE = "state_conflict"; end
  class Unauthenticated < Error; CODE = "session_invalid"; end
  class RateLimited < Error; CODE = "too_many_requests"; end

  module_function

  def normalize_email(email)
    email = email.to_s.strip.downcase
    raise InvalidRequest, "enter a valid email address" unless email.length <= 254 && EMAIL.match?(email)

    email
  end

  def normalize_name(name, what)
    name = name.to_s.gsub(/[[:cntrl:][:space:]]+/, " ").strip
    raise InvalidRequest, "#{what} is required" if name.empty?
    raise InvalidRequest, "#{what} must be at most #{MAX_NAME} characters" if name.length > MAX_NAME

    name
  end

  # Addresses of those behind a merchant who get mail about its money (its
  # owners and admins). Empty for merchants without an organisation.
  def notification_emails(db, merchant_id:)
    db[MEMBERSHIPS].join(Merchants::TABLE, organisation_id: :organisation_id)
                   .join(USERS, id: Sequel[:memberships][:user_id])
                   .where(Sequel[:merchants][:id] => merchant_id, role: Jwallet::Policy.team_roles_that_may("hear.by_email"))
                   .order(Sequel[:memberships][:created_at]).select_map(:email)
  end
end
