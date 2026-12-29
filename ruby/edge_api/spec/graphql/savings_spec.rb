# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Savings do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:wallet_id) { BuyerGraphqlHelpers::WALLET_ID }
  let(:now) { Google::Protobuf::Timestamp.new(seconds: 1_798_500_000) }
  let(:pot) do
    v1::Pot.new(id: "p-1", name: "Lisbon", balance: usd(2_500), goal: usd(50_000), target_on: "2027-05-01", created_at: now)
  end

  before { stub_wallet(balance: 7_500) }

  def mutate(name, input, fields = "wallet { available { amountMinor } }")
    type = "#{name[0].upcase}#{name[1..]}Input"
    run_graphql("mutation($input: #{type}!) { #{name}(input: $input) { #{fields} errors { code message } } }",
                variables: { "input" => input }).dig("data", name)
  end

  def move(**input)
    mutate("movePotMoney", { "id" => "p-1", "amountMinor" => "500", "idempotencyKey" => "k", **input }, "pot { id }")
  end

  it "lists the pots, what they hold and round-ups" do
    round_ups = v1::RoundUps.new(pot_id: "p-1", multiple: 2, waiting: usd(150), purchases: 3)
    allow(savings_stub).to receive(:list_pots).with(having_attributes(wallet_id:), anything)
                                              .and_return(v1::ListPotsResponse.new(pots: [pot], total: usd(2_500), round_ups:))
    query = "{ viewer { wallet { savings { total { amountMinor } pots { name goal { amountMinor } targetOn goalReached } " \
            "roundUps { potId multiple purchases waiting { amountMinor } } } } } }"
    expect(run_graphql(query).dig("data", "viewer", "wallet", "savings")).to eq(
      "total" => { "amountMinor" => "2500" },
      "pots" => [{ "name" => "Lisbon", "goal" => { "amountMinor" => "50000" }, "targetOn" => "2027-05-01",
                   "goalReached" => false }],
      "roundUps" => { "potId" => "p-1", "multiple" => 2, "purchases" => 3, "waiting" => { "amountMinor" => "150" } }
    )
  end

  it "shows one pot with its moves, and nothing for a pot that is not there" do
    move = v1::PotMove.new(id: "m-1", amount: usd(75), kind: :POT_MOVE_KIND_ROUND_UP, purchases: 2, created_at: now)
    allow(savings_stub).to receive(:get_pot).and_return(v1::GetPotResponse.new(pot:, moves: [move], next_cursor: "c"))
    query = '{ viewer { wallet { pot(id: "p-1") { moves(first: 5) { nextCursor entries { kind purchases } } } } } }'
    expect(run_graphql(query).dig("data", "viewer", "wallet", "pot", "moves"))
      .to eq("nextCursor" => "c", "entries" => [{ "kind" => "ROUND_UP", "purchases" => 2 }])
    allow(savings_stub).to receive(:get_pot).and_raise(GRPC::NotFound)
    expect(run_graphql(query).dig("data", "viewer", "wallet", "pot")).to be_nil
  end

  it "opens a pot and answers with the wallet" do
    wanted = having_attributes(wallet_id:, name: "Lisbon", goal_minor: 50_000, target_on: "2027-05-01", first_minor: 0,
                               idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "k"))
    allow(savings_stub).to receive(:create_pot).with(wanted, anything).and_return(v1::PotResponse.new(pot:))
    input = { "name" => "Lisbon", "goalMinor" => "50000", "targetOn" => "2027-05-01", "idempotencyKey" => "k" }
    expect(mutate("createPot", input, "pot { id } wallet { available { amountMinor } }"))
      .to eq("pot" => { "id" => "p-1" }, "wallet" => { "available" => { "amountMinor" => "7500" } }, "errors" => [])
  end

  it "changes, closes and rounds up" do
    allow(savings_stub).to receive(:update_pot).with(having_attributes(goal_minor: 0, target_on: ""), anything)
                                               .and_return(v1::PotResponse.new(pot:))
    off = v1::RoundUpsResponse.new
    allow(savings_stub).to receive_messages(close_pot: v1::PotResponse.new(pot:), set_round_ups: off,
                                            turn_off_round_ups: off, move_round_ups: off)
    { "updatePot" => { "id" => "p-1", "name" => "Porto" }, "closePot" => { "id" => "p-1", "idempotencyKey" => "k" },
      "setRoundUps" => { "potId" => "p-1", "multiple" => 5 }, "turnOffRoundUps" => {},
      "moveRoundUps" => { "idempotencyKey" => "k" } }.each do |name, input|
      expect(mutate(name, input)).to eq("wallet" => { "available" => { "amountMinor" => "7500" } }, "errors" => [])
    end
    expect(savings_stub).to have_received(:set_round_ups).with(having_attributes(pot_id: "p-1", multiple: 5), anything)
  end

  it "says why money cannot move" do
    { refused("insufficient_funds", "insufficient funds") => "INSUFFICIENT_FUNDS",
      refused("money_owed", "Pay back first") => "MONEY_OWED", refused("too_many_pots", "Up to 20") => "TOO_MANY",
      GRPC::NotFound.new("pot not found", { "error-code" => "resource_missing" }) => "NOT_FOUND",
      GRPC::Unavailable.new("down") => "RETRY" }.each do |error, code|
      allow(savings_stub).to receive(:move_pot_money).and_raise(error)
      expect(move).to include("pot" => nil, "errors" => [include("code" => code)])
    end
    expect(move("amountMinor" => "0")).to include("errors" => [include("code" => "INVALID")])
  end
end
