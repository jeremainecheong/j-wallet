# frozen_string_literal: true

RSpec.describe Jwallet::Demo::HelpQuestions do
  let(:asked) { described_class::ASKED }

  it "starts every conversation with the person who asks, in the past" do
    asked.each do |question|
      laters = question[:says].map(&:first)
      expect(question[:says].first.first(2)).to eq([0, :them])
      expect(laters).to eq(laters.sort)
      expect(laters.last).to be < question[:hours]
    end
  end

  it "uses topics and lengths that core accepts" do
    expect(asked.map { it[:topic] } - HelpDesk::TOPICS).to be_empty
    expect(asked.flat_map { it[:says] }.map { it.last.length }.max).to be <= HelpDesk::MAX_BODY
  end

  it "leaves somebody waiting and Ines answered" do
    last_word = asked.to_h { |question| [question[:email], question[:says].map { it[1] }.reject { it == :note }.last] }
    expect(last_word.values.count(:them)).to be >= 3
    expect(last_word[Jwallet::Demo::Catalog::INES.email]).to eq(:us)
  end
end
