# frozen_string_literal: true

# A place a shop sells from.
module LocationPresenter
  module_function

  def call(location)
    { "id" => location.id, "object" => "location", "name" => location.name, "address" => location.address,
      "closed" => location.closed }
  end
end
