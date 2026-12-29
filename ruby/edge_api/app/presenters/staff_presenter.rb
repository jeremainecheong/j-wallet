# frozen_string_literal: true

# Someone who stands at a shop's tills.
module StaffPresenter
  module_function

  def call(person)
    { "id" => person.id, "object" => "staff_member", "name" => person.name, "locations" => person.location_ids.to_a,
      "locked" => person.locked }
  end
end
