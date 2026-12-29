# frozen_string_literal: true

require "jwallet/core/push_service"

RSpec.describe Jwallet::Core::PushService, :db do
  def v1 = Jwallet::Core::V1

  subject(:push) { described_class.new(db:) }

  let(:email) { "push-#{SecureRandom.hex(6)}@example.com" }
  let(:owner) { "buyer:#{SecureRandom.uuid}" }
  let(:endpoint) { "https://fcm.googleapis.com/fcm/send/#{SecureRandom.hex(16)}" }
  let(:keys) { { p256dh: ["\x04#{'k' * 64}"].pack("m0"), auth: ["a" * 16].pack("m0") } }

  def turn_on(**) = push.save_push_device(v1::SavePushDeviceRequest.new(owner:, endpoint:, **keys, **), nil)
  def settings(**) = push.get_push_settings(v1::GetPushSettingsRequest.new(owner:, endpoint:, **), nil)

  it "is off until a device says yes, then says what it shows" do
    expect(settings).to have_attributes(on: false, public_key: a_string_matching(/\A[\w-]{87}\z/))
    expect(turn_on).to have_attributes(on: true, show_details: false)
    expect(turn_on(show_details: true)).to have_attributes(on: true, show_details: true)
    expect(settings.preferences.map(&:category)).to eq(%w[transfers requests refunds pickups shops])
  end

  it "greets a device once" do
    3.times { turn_on }
    messages = db[Sequel[:integration][:push_messages]].join(Sequel[:integration][:push_subscriptions],
                                                             id: :subscription_id).where(owner:)
    expect(messages.select_map(:dedupe_key)).to eq(["hello"])
  end

  it "remembers a choice for all the owner's devices" do
    changed = push.set_push_preference(v1::SetPushPreferenceRequest.new(owner:, category: "refunds"), nil)
    expect(changed.preferences.reject(&:enabled).map(&:category)).to eq(["refunds"])
    expect(settings.preferences.find { it.category == "refunds" }.enabled).to be(false)
  end

  it "lets a device go by its address alone" do
    turn_on
    push.remove_push_device(v1::RemovePushDeviceRequest.new(audience: "buyer", endpoint:), nil)
    expect(settings.on).to be(false)
  end

  it "refuses addresses that are not a push service's, and owners that are not one" do
    inside = v1::SavePushDeviceRequest.new(owner:, endpoint: "https://core.internal/x", **keys)
    expect { push.save_push_device(inside, nil) }.to raise_error(GRPC::InvalidArgument)
    expect { settings(owner: "merchant:#{SecureRandom.uuid}") }.to raise_error(GRPC::InvalidArgument)
  end

  describe "signing out" do
    it "ends every device of a buyer who signs out everywhere" do
      started = BuyerAccounts.start_sign_in(db, email:)
      buyer_id = BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]).dig("account",
                                                                                                                "buyer_id")
      turn_on(owner: "buyer:#{buyer_id}")
      BuyerAccounts.sign_out_everywhere!(db, buyer_id)
      expect(settings(owner: "buyer:#{buyer_id}").on).to be(false)
    end

    it "ends the device of a dashboard session that is signed out, and only that one" do
      started = Accounts::SignIn.start(db, email:)
      user_id = Accounts::SignIn.verify(db, sign_in_id: started["sign_in_id"], code: started["code"]).dig("user", "id")
      here, there = Array.new(2) { Jwallet::Shared::Db.transaction(db) { Accounts::Sessions.create!(db, user_id:) }["session_id"] }
      other = "#{endpoint}2"
      turn_on(owner: "user:#{user_id}", session_id: here)
      turn_on(owner: "user:#{user_id}", session_id: there, endpoint: other)
      Accounts::Sessions.revoke(db, user_id:, session_id: here)
      expect([endpoint, other].map { settings(owner: "user:#{user_id}", endpoint: it).on }).to eq([false, true])
      Accounts::Sessions.revoke(db, user_id:)
      expect(settings(owner: "user:#{user_id}", endpoint: other).on).to be(false)
    end
  end
end
