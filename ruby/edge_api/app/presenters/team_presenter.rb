# frozen_string_literal: true

# Team accounts as the dashboard sees them.
module TeamPresenter
  module_function

  def user(user) = { "id" => user.id, "email" => user.email, "name" => user.name }

  def organisation(organisation)
    { "id" => organisation.id, "name" => organisation.name, "role" => organisation.role.downcase,
      "permissions" => organisation.permissions.to_a, "test_merchant" => organisation.test_merchant_id.presence,
      "live_merchant" => organisation.live_merchant_id.presence, "live_open" => organisation.live_open,
      "locations" => locations(organisation) }
  end

  def member(member)
    { "id" => member.user_id, "email" => member.email, "name" => member.name, "role" => member.role.downcase,
      "joined" => member.created_at_unix, "last_sign_in" => time(member.last_sign_in_at_unix),
      "locations" => locations(member) }
  end

  def invite(invite)
    { "id" => invite.id, "organisation" => invite.organisation_id, "organisation_name" => invite.organisation_name.presence,
      "email" => invite.email, "role" => invite.role.downcase, "locations" => locations(invite),
      "inviter" => invite.inviter.presence,
      "created" => invite.created_at_unix, "expires_at" => invite.expires_at_unix }.compact
  end

  def session(session, current:)
    { "id" => session.id, "user_agent" => session.user_agent, "ip" => session.ip, "current" => current,
      "created" => session.created_at_unix, "last_seen" => session.last_seen_at_unix }
  end

  def api_key(key)
    { "id" => key.id, "name" => key.name, "prefix" => key.prefix, "created" => key.created_at_unix,
      "last_used" => time(key.last_used_at_unix), "expires_at" => time(key.expires_at_unix) }
  end

  def audit_event(event)
    { "id" => event.id, "action" => event.action, "target" => event.target, "detail" => JSON.parse(event.detail_json),
      "actor" => event.actor_name.presence || event.actor_email, "created" => event.created_at_unix }
  end

  def time(unix) = unix.zero? ? nil : unix
  # Where somebody may be: ids, or nil for everywhere.
  def locations(someone) = someone.within&.location_ids&.to_a
  private_class_method :time, :locations
end
