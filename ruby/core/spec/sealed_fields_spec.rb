# frozen_string_literal: true

require_relative "spec_helper"
require "jwallet/core/sealed_fields"

RSpec.describe Jwallet::Core::SealedFields, :db do
  let(:cipher) { Jwallet::Shared::FieldCipher }
  let(:buyer_id) { SecureRandom.uuid }

  def names = db[Sequel[:identity][:buyer_profiles]].where(buyer_id:).get(%i[first_name last_name])
  def profile = Identity.status(db, buyer_id).fetch("profile")

  def submit(first_name = "Zoë")
    Identity.submit_profile(db, actor: "spec", key: SecureRandom.uuid, buyer_id:, first_name:, last_name: "Tan", country: "SG")
  end

  it "stores names encrypted and still notices when nothing changed" do
    submit
    expect(names).to all(start_with("enc1."))
    submit
    expect(profile).to eq("first_name" => "Zoë", "last_name" => "Tan", "country" => "SG", "version" => 1)
    submit("Zoe")
    expect(profile).to include("first_name" => "Zoe", "version" => 2)
  end

  it "encrypts names and secrets stored as plain text, once" do
    submit
    db[Sequel[:identity][:buyer_profiles]].where(buyer_id:).update(first_name: "Old", last_name: "Row")
    expect(profile).to include("first_name" => "Old", "last_name" => "Row")

    merchant_id = new_merchant
    endpoint = Jwallet::WebhookDispatcher::Endpoints.create(Jwallet::WebhookDispatcher.prepare(db), merchant_id:, url: "https://shop.example/h")
    reply = { actor: "spec:#{merchant_id}", operation: "webhook_endpoints.create", idem_key: "k" }
    replies = db[Sequel[:integration][:idempotency_requests]].where(reply)
    replies.insert(**reply, fingerprint: Sequel.blob("f"), status: "DONE",
                            response: Sequel.cast(JSON.generate(id: endpoint["id"], secret: "whsec_old"), :jsonb))

    described_class.new(db).refresh

    expect(names).to all(start_with("enc1."))
    expect(profile).to include("first_name" => "Old", "last_name" => "Row")
    stored = replies.get(Sequel.lit("response->>'secret'"))
    expect(Jwallet::WebhookDispatcher::Endpoints.reveal(endpoint["id"], stored)).to eq("whsec_old")
    before = names
    described_class.new(db).refresh
    expect(names).to eq(before)
  end

  it "makes people from before the name index findable, once, and again after a key change" do
    submit
    row = db[Sequel[:identity][:buyer_profiles]].where(buyer_id:)
    tokens = -> { row.get(Sequel.function(:array_to_string, :name_tokens, " ")).split }
    before = tokens.call
    row.update(name_tokens: nil)
    expect(described_class.new(db).refresh["buyer_profiles.name_tokens"].rewritten).to be >= 1
    expect(tokens.call).to eq(before)

    old = ENV.fetch("JWALLET_FIELD_KEYS")
    cipher.default = cipher.new("next:#{'0f' * 32},#{old}")
    described_class.new(db).refresh
    expect(tokens.call).to all(start_with("next."))
  ensure
    cipher.default = nil
    described_class.new(db).refresh # other specs read these rows with the usual key
  end

  it "leaves a value alone when its key is gone, and says so" do
    submit
    lost = cipher.new("lost:#{'0f' * 32}").encrypt("Zoë", context: "buyer_profiles.first_name:#{buyer_id}")
    db[Sequel[:identity][:buyer_profiles]].where(buyer_id:).update(first_name: lost)
    expect(described_class.new(db).refresh["buyer_profiles.first_name"].unreadable).to be >= 1
    expect(names.first).to eq(lost)
  end
end
