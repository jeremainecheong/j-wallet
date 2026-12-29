# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Mailer::Queue, :db do
  let(:owner) { "buyer:#{SecureRandom.uuid}" }

  it "queues one email per key, however often it is asked" do
    ids = Array.new(3) { enqueue(dedupe_key: "welcome/1") }
    expect(ids.compact.size).to eq(1)
    expect(queue.count).to eq(1)
  end

  it "queues one email when the same key is queued at the same moment" do
    ids = Array.new(6) { Thread.new { enqueue(dedupe_key: "welcome/race") } }.map(&:value)
    expect(ids.compact.size).to eq(1)
  end

  it "rolls back with the change it is about" do
    expect do
      Jwallet::Shared::Db.transaction(db) do
        Jwallet::Mailer.enqueue(db, template: "welcome", to: "ana@example.com", dedupe_key: "x")
        raise "payment failed"
      end
    end.to raise_error("payment failed")
    expect(queue.count).to eq(0)
  end

  it "keeps codes encrypted" do
    id = enqueue(template: "sign_in_code", dedupe_key: "sign_in_code/1", secrets: { code: "481920" })
    row = queue.where(id:).first
    expect(row[:secrets].to_s).not_to include("481920")
    expect(row[:data].to_s).not_to include("481920")
    expect(Jwallet::Mailer::Vault.open(row[:secrets].to_s, context: "sign_in_code/1")).to eq("code" => "481920")
    expect { Jwallet::Mailer::Vault.open(row[:secrets].to_s, context: "sign_in_code/2") }
      .to raise_error(OpenSSL::Cipher::CipherError)
  end

  it "refuses an email it could not write, before anything commits" do
    expect { enqueue(template: "sign_in_code") }.to raise_error(ArgumentError, /needs code/)
    expect do
      enqueue(template: "sign_in_code", data: { code: "1" }, secrets: { code: "1" })
    end.to raise_error(ArgumentError, /secrets/)
    expect { enqueue(to: "a@b.example, c@d.example") }.to raise_error(ArgumentError, /recipient/)
    expect { enqueue(template: "nope") }.to raise_error(Jwallet::Mailer::Templates::Unknown)
  end

  it "leaves out optional emails the owner turned off, and never the required ones" do
    admin_db[Jwallet::Mailer::Preferences::TABLE].insert(owner:, category: "transfers", enabled: false)
    data = Jwallet::Mailer::Samples::DATA["money_received"]
    expect(enqueue(template: "money_received", owner:, data:)).to be_nil
    expect(enqueue(template: "card_added", owner:, data: { brand: "visa", last4: "4242" })).not_to be_nil
  end
end
