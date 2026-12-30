# frozen_string_literal: true

module Risk
  # Stands in for a Check when there is nothing to check: checks are off, or
  # the request names something that does not exist and will fail by itself.
  module Unchecked
    module_function

    def enforce!(_db, **) = nil
    def held? = false
    def clear?(**) = true
    def review!(_db) = nil
    def record(_reference_id = nil) = nil
  end
end
