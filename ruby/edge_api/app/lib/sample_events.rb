# frozen_string_literal: true

require "yaml"

# The data a test webhook event carries: the example the API's own description
# (openapi/v1.yaml) gives for each event type, so what a merchant tries out is
# what the documentation shows.
module SampleEvents
  EVENTS = YAML.safe_load_file(Rails.root.join("openapi/v1.yaml")).fetch("x-events").freeze

  module_function

  # nil for a type jwallet does not send.
  def data(type) = EVENTS.dig(type, "example")
end
