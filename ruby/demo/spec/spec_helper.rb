# frozen_string_literal: true

require_relative "../lib/jwallet/demo"

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.order = :random
end
