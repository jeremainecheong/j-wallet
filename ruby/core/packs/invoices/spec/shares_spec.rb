# frozen_string_literal: true

# Money split over payments must add up to the invoice, to the cent, whatever the amounts.
RSpec.describe "How payments share an invoice's lines" do # rubocop:disable RSpec/DescribeClass -- Invoices::Shares is private to the pack
  let(:random) { Random.new(330) }

  def of(...) = Invoices.const_get(:Shares).of(...)

  def lines
    Array.new(random.rand(1..8)) do
      amount = random.rand(0..50_000)
      { name: "x", amount:, tax: random.rand(0..(amount / 5)) }
    end << { name: "y", amount: 500, tax: 41 }
  end

  def payments(total)
    paid = []
    paid << random.rand(1..(total - paid.sum)) while paid.sum < total
    paid
  end

  it "adds up for five hundred random invoices" do
    500.times do
      whole = lines
      amounts = payments(whole.sum { it[:amount] })
      shares = amounts.each_with_index.map { |amount, i| of(whole, amounts.first(i), amount) }
      expect(shares.map { |share| share.sum { it[:amount] } }).to eq(amounts)
      expect(shares.flatten.sum { it[:tax] }).to eq(whole.sum { it[:tax] })
      expect(shares.flatten).to all(satisfy { it[:amount].positive? && it[:tax].between?(0, it[:amount]) })
    end
  end
end
