# frozen_string_literal: true

require "jwallet/shadow"

RSpec.describe Jwallet::Shadow::Comparison do
  let(:names) { Jwallet::Shadow::Names.new }
  let(:one) { SecureRandom.uuid }
  let(:other) { SecureRandom.uuid }

  def differences(old, new, **) = described_class.new(names, **).call(old, new)
  def moment(seconds) = Jwallet::Shadow::Tree::Moment.new(seconds)

  it "finds the field that differs, however deep" do
    old = { "order" => { "lines" => [{ "price" => 500 }, { "price" => 700 }] }, "code" => 0 }
    new = { "order" => { "lines" => [{ "price" => 500 }, { "price" => 701 }] }, "code" => 0 }
    expect(differences(old, new).map(&:to_h)).to eq([{ field: "order.lines[].price", old: 700, new: 701 }])
  end

  it "takes a missing field, another length and another kind for a difference" do
    expect(differences({ "a" => 1 }, {}).size).to eq(1)
    expect(differences({ "a" => [1, 2] }, { "a" => [1] }).map(&:new)).to eq(["1 entries"])
    expect(differences({ "a" => nil }, { "a" => 0 }).size).to eq(1)
  end

  it "lets a new id be another one, as long as it stands for the same thing from then on" do
    expect(differences({ "id" => one }, { "id" => other })).to be_empty
    expect(differences({ "note" => "order #{one} was paid" }, { "note" => "order #{other} was paid" })).to be_empty
    expect(differences({ "id" => one }, { "id" => SecureRandom.uuid }).size).to eq(1)
    expect(differences({ "id" => SecureRandom.uuid }, { "id" => other }).size).to eq(1)
  end

  it "wants an id from the real traffic on both sides, not somebody else's" do
    expect(differences({ "id" => one }, { "id" => other }, used_before: Set[one]).size).to eq(1)
    expect(differences({ "id" => one }, { "id" => other }, used_before: Set[other]).size).to eq(1)
    expect(differences({ "id" => one }, { "id" => one }, used_before: Set[one])).to be_empty
  end

  it "knows short random codes by where they stand and what they look like" do
    expect(differences({ "sale" => { "code" => "qkxfhdaqcn", "confirmation" => "0417" } },
                       { "sale" => { "code" => "nhqj2qu2u9", "confirmation" => "9932" } })).to be_empty
    expect(differences({ "sale" => { "code" => "qkxfhdaqcn" } }, { "sale" => { "code" => "abcdefghjk" } }).size).to eq(1)
    expect(differences({ "sale" => { "confirmation" => "0417" } }, { "sale" => { "confirmation" => "" } }).size).to eq(1)
  end

  it "takes two customers with the same four digits for what they are" do
    expect(differences({ "sale" => { "confirmation" => "0417" } }, { "sale" => { "confirmation" => "1111" } })).to be_empty
    expect(differences({ "sale" => { "confirmation" => "0417" } }, { "sale" => { "confirmation" => "2222" } })).to be_empty
  end

  it "never forgives another error code, state, plan, amount in words or card" do
    { "error_code" => %w[insufficient_funds insufficient_balance], "status" => %w[PAID EXPIRED],
      "note" => ["$5.00 off", "$5.01 off"],
      "last4" => %w[4242 1881] }.each do |field, (old, new)|
      expect(differences({ field => old, "in" => { field => old } }, { field => new, "in" => { field => new } }).size).to eq(2),
                                                                                                                          field
    end
    expect(differences({ "plan" => { "code" => "starter" } }, { "plan" => { "code" => "premium" } }).size).to eq(1)
    expect(differences({ "cards" => [{ "last4" => "4242" }] }, { "cards" => [{ "last4" => "1881" }] }).size).to eq(1)
  end

  it "allows a few seconds between two moments and no more" do
    expect(differences({ "at" => moment(100.0) }, { "at" => moment(104.9) })).to be_empty
    expect(differences({ "at" => moment(100.0) }, { "at" => moment(105.1) }).size).to eq(1)
    expect(differences({ "at" => "2027-01-01T10:00:00Z" }, { "at" => "2027-01-01T10:00:02.5Z" })).to be_empty
    expect(differences({ "at" => "2027-01-01T10:00:00Z" }, { "at" => "2027-01-01T11:00:00Z" }).size).to eq(1)
    expect(differences({ "at" => moment(100.0) }, { "at" => moment(900.0) }, times: false)).to be_empty
  end

  it "looks into JSON" do
    expect(differences({ "data" => %({"id":"#{one}","n":1}) }, { "data" => %({"n":1,"id":"#{other}"}) })).to be_empty
    expect(differences({ "data" => '{"n":1}' }, { "data" => '{"n":2}' }).map(&:field)).to eq(["data.n"])
  end

  it "keeps the kind of a token" do
    secret = "1a2b3c4d5e6f7g8h9i0j"
    expect(differences({ "key" => "sk_test_#{secret}" }, { "key" => "sk_test_#{secret.reverse}" })).to be_empty
    expect(differences({ "key" => "sk_test_#{secret}x" }, { "key" => "pk_test_#{secret.reverse}x" }).size).to eq(1)
  end
end
