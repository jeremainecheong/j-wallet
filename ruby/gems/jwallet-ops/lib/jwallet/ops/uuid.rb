# frozen_string_literal: true

module Jwallet
  module Ops
    # UUID text check, so a typo returns "not found" instead of a database error.
    module Uuid
      PATTERN = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

      module_function

      def valid?(value) = value.is_a?(String) && PATTERN.match?(value)
    end
  end
end
