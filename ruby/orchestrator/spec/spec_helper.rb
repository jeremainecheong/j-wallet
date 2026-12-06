# frozen_string_literal: true

require "securerandom"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator"
require_relative "support/fakes"

# Specs tagged :db need CockroachDB with migrations applied and DATABASE_URL
# set (CI always sets it). Workflow specs use Temporal's time-skipping test
# server, which the SDK downloads on first use.
RSpec.configure do |config|
  config.before(:each, :db) do
    skip "DATABASE_URL is not set; run make up migrate and export it" if ENV["DATABASE_URL"].to_s.empty?
  end
  config.disable_monkey_patching!
end

# One time-skipping Temporal test server per process, started on first use.
module TemporalEnv
  def self.env
    @env ||= Temporalio::Testing::WorkflowEnvironment.start_time_skipping.tap do |env|
      at_exit { env.shutdown }
    end
  end
end
