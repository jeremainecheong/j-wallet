# frozen_string_literal: true

require "securerandom"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator"
require_relative "support/fakes"

RSpec.configure(&:disable_monkey_patching!)

# One time-skipping Temporal test server per process, started on first use.
module TemporalEnv
  def self.env
    @env ||= Temporalio::Testing::WorkflowEnvironment.start_time_skipping.tap do |env|
      at_exit { env.shutdown }
    end
  end
end
