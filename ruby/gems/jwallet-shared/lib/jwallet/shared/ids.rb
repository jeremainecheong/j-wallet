# frozen_string_literal: true

module Jwallet
  module Shared
    # Ids are UUIDs everywhere. Checking the shape before querying turns a
    # malformed id into "not found" instead of a database type error.
    module Ids
      UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

      module_function

      def uuid?(value) = value.is_a?(String) && value.match?(UUID)
    end
  end
end
