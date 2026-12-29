# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Schedules do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:wallet_id) { BuyerGraphqlHelpers::WALLET_ID }
  let(:friend) { "4f1c2d3e-5a6b-4c7d-8e9f-0a1b2c3d4e5f" }
  let(:schedule) do
    v1::Schedule.new(id: "s-1", amount: usd(45_000), note: "Rent", every: :SCHEDULE_EVERY_MONTH, first_on: "2027-01-01",
                     next_on: "2027-02-01", to_email: "tom@example.com", to_owner_id: friend)
  end
  let(:terms) do
    { "amountMinor" => "45000", "note" => "Rent", "every" => "MONTH", "firstOn" => "2027-01-01", "timeZone" => "Asia/Singapore",
      "idempotencyKey" => "k" }
  end

  before { stub_wallet(balance: 7_500) }

  def mutate(name, input)
    type = "#{name[0].upcase}#{name[1..]}Input"
    run_graphql("mutation($input: #{type}!) { #{name}(input: $input) { schedule { id every } errors { code message } } }",
                variables: { "input" => input }).dig("data", name)
  end

  it "lists what is planned" do
    allow(schedules_stub).to receive(:list_schedules).with(having_attributes(wallet_id:), anything)
                                                     .and_return(v1::ListSchedulesResponse.new(schedules: [schedule]))
    query = "{ viewer { wallet { schedules { amount { amountMinor } note every nextOn untilOn paused " \
            "missedWhy toEmail potName } } } }"
    expect(run_graphql(query).dig("data", "viewer", "wallet", "schedules")).to eq(
      [{ "amount" => { "amountMinor" => "45000" }, "note" => "Rent", "every" => "MONTH", "nextOn" => "2027-02-01",
         "untilOn" => nil, "paused" => false, "missedWhy" => nil, "toEmail" => "tom@example.com", "potName" => nil }]
    )
  end

  it "plans a payment into a pot" do
    wanted = having_attributes(wallet_id:, pot_id: "p-1", to_wallet_id: "", note: "Rent", every: :SCHEDULE_EVERY_MONTH,
                               first_on: "2027-01-01", until_on: "", time_zone: "Asia/Singapore", amount: usd(45_000),
                               idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "k"))
    allow(schedules_stub).to receive(:create_schedule).with(wanted, anything).and_return(v1::ScheduleResponse.new(schedule:))
    expect(mutate("createSchedule", { **terms, "potId" => "p-1" }))
      .to eq("schedule" => { "id" => "s-1", "every" => "MONTH" }, "errors" => [])
  end

  it "plans a payment to a person by buyer id, never to the buyer themselves" do
    allow(wallet_stub).to receive(:open_wallet).with(having_attributes(owner_id: friend), anything)
                                               .and_return(v1::OpenWalletResponse.new(wallet_id: "w-2"))
    allow(schedules_stub).to receive(:create_schedule).with(having_attributes(pot_id: "", to_wallet_id: "w-2"), anything)
                                                      .and_return(v1::ScheduleResponse.new(schedule:))
    expect(mutate("createSchedule", { **terms, "toBuyerId" => friend })["errors"]).to be_empty
    own = mutate("createSchedule", { **terms, "toBuyerId" => BuyerGraphqlHelpers::BUYER_ID })
    expect(own.dig("errors", 0, "code")).to eq("INVALID")
  end

  it "changes, skips and passes on what core says" do
    change = having_attributes(schedule_id: "s-1", change: :SCHEDULE_CHANGE_SKIP, skip_on: "2027-02-01")
    allow(schedules_stub).to receive(:change_schedule).with(change, anything).and_return(v1::ScheduleResponse.new(schedule:))
    expect(mutate("changeSchedule", { "id" => "s-1", "change" => "SKIP", "skipOn" => "2027-02-01" })["errors"]).to be_empty
    missing = GRPC::NotFound.new("schedule not found", { "error-code" => "resource_missing" })
    allow(schedules_stub).to receive(:update_schedule).and_raise(missing)
    expect(mutate("updateSchedule", { "id" => "x", "amountMinor" => "5" }).dig("errors", 0, "code")).to eq("NOT_FOUND")
  end
end
