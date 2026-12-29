# frozen_string_literal: true

# Someone who stands at a shop's tills.
module StaffPresenter
  module_function

  def call(person)
    { "id" => person.id, "object" => "staff_member", "name" => person.name, "locations" => person.location_ids.to_a,
      "locked" => person.locked }
  end

  def settings(settings) = { "object" => "staff_settings", "clock" => settings.clock, "share_tips" => settings.share_tips }

  def shift(shift)
    { "id" => shift.id, "object" => "shift", "staff" => shift.staff_id, "name" => shift.name,
      "location" => shift.location_id.presence, "started" => shift.started_at.seconds, "ended" => shift.ended_at&.seconds,
      "changed" => shift.changed }
  end

  # What one person sold, worked and got in tips.
  def report(person)
    amounts = %w[amount refunded tips tips_due].to_h { [it, person[it].amount_minor] }
    { "staff" => person.staff_id.presence, "name" => person.name.presence, "sales" => person.sales, **amounts,
      "currency" => person.amount.currency.downcase, "seconds" => person.seconds, "working" => person.working }
  end
end
