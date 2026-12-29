# frozen_string_literal: true

require "jwallet/orchestrator/habits"

RSpec.describe Jwallet::Orchestrator::Habits do
  describe described_class::RunRoundUps do
    it "asks core for more until a page comes back short" do
      stub = instance_double(Jwallet::Core::V1::SavingsService::Stub)
      pages = [[200, 12], [31, 4]].map { |looked_at, moved| Jwallet::Core::V1::RunRoundUpsResponse.new(looked_at:, moved:) }
      allow(stub).to receive(:run_round_ups).and_return(*pages)
      expect(described_class.new(stub:).execute).to eq("moved" => 16)
      expect(stub).to have_received(:run_round_ups).twice
    end
  end

  it "moves planned payments and warns about them, page by page" do
    v1 = Jwallet::Core::V1
    stub = instance_double(v1::SchedulesService::Stub)
    allow(stub).to receive_messages(run_schedules: v1::RunSchedulesResponse.new(looked_at: 3, moved: 2),
                                    warn_schedules: v1::WarnSchedulesResponse.new(looked_at: 1, warned: 1))
    expect(described_class::RunSchedules.new(stub:).execute).to eq("moved" => 2)
    expect(described_class::WarnSchedules.new(stub:).execute).to eq("warned" => 1)
  end

  it "counts the messages about budgets" do
    v1 = Jwallet::Core::V1
    stub = instance_double(v1::SpendingService::Stub, check_budgets: v1::CheckBudgetsResponse.new(looked_at: 5, told: 2))
    expect(described_class::CheckBudgets.new(stub:).execute).to eq("told" => 2)
  end

  it "has an activity for every habit the sweep runs" do
    names = described_class::ACTIVITIES.map { Temporalio::Activity::Definition::Info.from_activity(it).name }
    expect(described_class::Sweep::HABITS).to match_array(names)
  end
end
