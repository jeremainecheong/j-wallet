# frozen_string_literal: true

require "json"

RSpec.describe Tax do
  describe "the sum" do
    JSON.parse(File.read(File.join(__dir__, "fixtures/tax_quotes.json"))).each do |example|
      it "is right for #{example['why']}" do
        rates = example["lines"].filter_map(&:last).uniq.to_h do |ppm|
          ["rate-#{ppm}", { id: "rate-#{ppm}", name: "Tax", percent_ppm: ppm }]
        end
        lines = example["lines"].map do |amount, ppm|
          { name: "x", quantity: 1, amount:, tax_rate_id: ppm ? "rate-#{ppm}" : described_class::UNTAXED }
        end
        quote = Tax::Quote.new(rates, inclusive: example["inclusive"]).call(lines)
        expect([quote[:lines].map { it[:amount] }, quote[:lines].map { it[:tax] }]).to eq([example["due"], example["tax"]])
      end
    end

    it "adds up whatever is sold" do
      random = Random.new(370)
      500.times do
        rates = Array.new(3) { |i| [i, { id: i, name: "Rate #{i}", percent_ppm: random.rand(0..300_000) }] }.to_h
        lines = Array.new(random.rand(1..12)) do
          { name: "x", quantity: 1, amount: random.rand(0..5_000), tax_rate_id: random.rand(3) }
        end
        [true, false].each do |inclusive|
          quote = Tax::Quote.new(rates, inclusive:).call(lines)
          expect(quote[:total]).to eq(quote[:lines].sum { it[:amount] })
          expect(quote[:tax]).to eq(quote[:taxes].sum { it[:amount] })
          expect(quote[inclusive ? :total : :subtotal]).to eq(lines.sum { it[:amount] })
          quote[:taxes].each do |tax|
            net = quote[:lines].select { it[:tax_name] == tax[:name] }.sum { it[:amount] - it[:tax] }
            expect(tax[:amount]).to be_within(1).of(net * tax[:percent_ppm] / 1_000_000.0)
          end
          part = random.rand(0..quote[:total])
          next if quote[:total].zero?

          scaled = described_class.scale(quote[:lines], amount: part)
          expect(scaled.sum { it[:amount] }).to eq(part)
          expect(scaled).to all(satisfy { it[:tax].between?(0, it[:amount]) })
        end
      end
    end

    it "keeps a line's own words and rate when it is scaled" do
      rate = { "a" => { id: "a", name: "GST", percent_ppm: 90_000 } }
      lines = Tax::Quote.new(rate,
                             inclusive: true).call([{ name: "Tea", quantity: 2, amount: 1_090, tax_rate_id: "a",
                                                      detail: "Hot" }])[:lines]
      expect(described_class.scale(lines, amount: 545)).to eq([lines.first.merge(amount: 545, tax: 45)])
      expect { described_class.scale(lines, amount: -1) }.to raise_error(described_class::InvalidRequest)
    end
  end

  describe "a shop's settings", :db do
    let(:merchant_id) { new_merchant }
    let(:merchant) { Merchants.find!(db, merchant_id) }

    def add(name, percent_ppm, **) = described_class.save_rate(db, merchant_id:, name:, percent_ppm:, **)
    def default = described_class.settings(db, merchant_id:)[:default_rate_id]

    def quoted(**line)
      described_class.quote(db, merchant: Merchants.find!(db, merchant_id),
                                lines: [{ name: "x", quantity: 1, amount: 1_000, **line }])[:tax]
    end

    it "starts without tax, and the first rate becomes the default" do
      expect(described_class.settings(db,
                                      merchant_id:)).to include(rates: [], default_rate_id: nil, inclusive: false, number: "",
                                                                time_zone: "UTC")
      expect(quoted).to eq(0)
      sales = add("Sales tax", 80_000)
      books = add("Books", 0)
      expect(default).to eq(sales[:id])
      expect([quoted, quoted(tax_rate_id: books[:id]), quoted(tax_rate_id: described_class::UNTAXED)]).to eq([80, 0, 0])
    end

    it "changes the next sale, and an item whose rate is gone uses the default" do
      sales = add("Sales tax", 80_000)
      food = add("Food", 20_000)
      add("Food", 30_000, id: food[:id])
      expect(quoted(tax_rate_id: food[:id])).to eq(30)
      described_class.archive_rate(db, merchant_id:, id: food[:id])
      expect(quoted(tax_rate_id: food[:id])).to eq(80)
      described_class.archive_rate(db, merchant_id:, id: sales[:id])
      expect([default, quoted, quoted(tax_rate_id: food[:id])]).to eq([nil, 0, 0])
    end

    it "keeps how prices are written and the number on receipts" do
      rate = add("GST", 90_000)
      saved = described_class.update(db, merchant_id:, default_rate_id: nil, inclusive: true, number: " M90\u202E-1 ")
      expect(saved).to include(default_rate_id: nil, inclusive: true, number: "M90 -1")
      described_class.update(db, merchant_id:, default_rate_id: rate[:id], inclusive: true, number: "")
      expect(quoted).to eq(83)
    end

    it "refuses what makes no sense, and other shops' rates" do
      [["", 1], ["x" * 41, 1], ["VAT", -1], ["VAT", 500_001]].each do |name, ppm|
        expect { add(name, ppm) }.to raise_error(described_class::InvalidRequest)
      end
      theirs = described_class.save_rate(db, merchant_id: new_merchant, name: "Theirs", percent_ppm: 1)[:id]
      expect { add("Mine", 1, id: theirs) }.to raise_error(described_class::NotFound)
      expect { described_class.archive_rate(db, merchant_id:, id: theirs) }.to raise_error(described_class::NotFound)
      expect do
        described_class.update(db, merchant_id:, default_rate_id: theirs, inclusive: false,
                                   number: "")
      end.to raise_error(described_class::NotFound)
      expect do
        described_class.update(db, merchant_id:, default_rate_id: "nope", inclusive: false,
                                   number: "")
      end.to raise_error(described_class::NotFound)
    end

    it "stops at a sensible number of rates" do
      stub_const("Tax::MAX_RATES", 2)
      2.times { |i| add("Rate #{i}", 1) }
      expect { add("One more", 1) }.to raise_error(described_class::InvalidRequest, /at most 2/)
    end
  end
end
