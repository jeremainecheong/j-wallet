# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Guard do
  let(:refused) { described_class::Refused }

  it "runs only when switched on by name" do
    expect { described_class.check_settings!({}) }.to raise_error(refused, /JWALLET_DEMO=1/)
    expect { described_class.check_settings!({ "JWALLET_DEMO" => "1", "STRIPE_SECRET_KEY" => "sk_test_x" }) }.not_to raise_error
  end

  it "refuses to run beside live money, naming the variable but not the key" do
    env = { "JWALLET_DEMO" => "1", "STRIPE_SECRET_KEY" => "sk_live_x9" }
    expect { described_class.check_settings!(env) }.to raise_error(refused) { |error|
      expect(error.message).to include("STRIPE_SECRET_KEY")
      expect(error.message).not_to include("x9")
    }
    expect { described_class.check_settings!({ "JWALLET_DEMO" => "1", "JWALLET_LIVE_MODE" => "1" }) }.to raise_error(refused)
  end

  it "refuses anything but the Stripe fake" do
    stripe = instance_double(Jwallet::Demo::FakeStripe, control: { "error" => "no such route" })
    expect { described_class.check_stripe!(stripe) }.to raise_error(refused)
  end

  it "refuses a database that holds someone else's merchants" do
    others = instance_double(Sequel::Dataset, count: 2)
    admin = instance_double(Sequel::Database, :[] => others)
    allow(Jwallet::Demo::World).to receive(:load).and_return(nil)
    expect { described_class.check_database!(admin) }.to raise_error(refused, /did not make/)
  end
end
