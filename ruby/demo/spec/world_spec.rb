# frozen_string_literal: true

RSpec.describe Jwallet::Demo::World do
  it "knows a world that was built with other people in it" do
    expect(described_class.new({ "cast" => described_class.cast })).to be_same_cast
    expect(described_class.new({ "buyers" => { "priya.ravenhill" => {} } })).not_to be_same_cast
  end
end
