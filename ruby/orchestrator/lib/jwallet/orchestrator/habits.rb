# frozen_string_literal: true

require "jwallet_proto"
require "jwallet/core_stub"
require "temporalio/activity"
require "temporalio/error"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # What wallets do by themselves because their owner asked once, such as
    # setting the change from purchases aside. Core decides what is due and
    # does it; these only come by often enough.
    module Habits
      V1 = Jwallet::Core::V1
      PAGE = 200
      MAX_PAGES = 50

      # Asks core for one page of work after another until a page is short.
      class Pages < Temporalio::Activity::Definition
        def initialize(stub: nil)
          super()
          @stub = stub
        end

        private

        # Yields for a response with looked_at; returns the responses.
        def pages
          (1..MAX_PAGES).each_with_object([]) do |_, seen|
            seen << yield
            return seen if seen.last.looked_at < PAGE
          end
        end

        def stub(service)
          @stub ||= Jwallet::CoreStub.build(service, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"), caller: "orchestrator")
        end
      end

      class RunRoundUps < Pages
        activity_name "RunRoundUps"

        def execute(_input = nil)
          { "moved" => pages { stub(V1::SavingsService).run_round_ups(V1::RunRoundUpsRequest.new(limit: PAGE)) }.sum(&:moved) }
        end
      end

      # Moves the planned payments that are due.
      class RunSchedules < Pages
        activity_name "RunSchedules"

        def execute(_input = nil)
          { "moved" => pages { stub(V1::SchedulesService).run_schedules(V1::RunSchedulesRequest.new(limit: PAGE)) }.sum(&:moved) }
        end
      end

      # Tells people a day ahead when they are short of what is due.
      class WarnSchedules < Pages
        activity_name "WarnSchedules"

        def execute(_input = nil)
          { "warned" => pages { stub(V1::SchedulesService).warn_schedules(V1::WarnSchedulesRequest.new(limit: PAGE)) }.sum(&:warned) }
        end
      end

      # Tells people whose budgets are nearly or fully used.
      class CheckBudgets < Pages
        activity_name "CheckBudgets"

        def execute(_input = nil)
          { "told" => pages { stub(V1::SpendingService).check_budgets(V1::CheckBudgetsRequest.new(limit: PAGE)) }.sum(&:told) }
        end
      end

      ACTIVITIES = [RunSchedules, WarnSchedules, RunRoundUps, CheckBudgets].freeze

      # Run by the wallet-habits schedule. One habit failing does not hold up
      # the others, but the run ends as failed so it shows.
      class Sweep < Temporalio::Workflow::Definition
        workflow_name "WalletHabitsSweep"

        HABITS = %w[RunSchedules WarnSchedules RunRoundUps CheckBudgets].freeze

        def execute(_input = nil)
          failed = []
          counts = HABITS.to_h do |habit|
            [habit, Temporalio::Workflow.execute_activity(habit, {}, start_to_close_timeout: 300,
                                                                     retry_policy: Temporalio::RetryPolicy.new(max_attempts: 3))]
          rescue Temporalio::Error::ActivityError => e
            failed << "#{habit}: #{e.cause&.message || e.message}"
            [habit, nil]
          end
          raise Temporalio::Error::ApplicationError.new(failed.join("; "), counts, non_retryable: true) if failed.any?

          counts
        end
      end

      WORKFLOWS = [Sweep].freeze
    end
  end
end
