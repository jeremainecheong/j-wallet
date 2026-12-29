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

  it "has an activity for every habit the sweep runs" do
    names = described_class::ACTIVITIES.map { Temporalio::Activity::Definition::Info.from_activity(it).name }
    expect(described_class::Sweep::HABITS).to match_array(names)
  end
end
