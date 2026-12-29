# frozen_string_literal: true

require "jwallet/core/savings_service"

RSpec.describe Jwallet::Core::SavingsService, :db do
  def v1 = Jwallet::Core::V1
  def idempotency = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def money(minor) = v1::Money.new(amount_minor: minor, currency: "USD")

  subject(:service) { described_class.new(db:) }

  let(:wallet_id) { new_wallet(balance: 5_000) }

  def create(**)
    service.create_pot(v1::CreatePotRequest.new(idempotency:, wallet_id:, name: "Lisbon", **), nil).pot
  end

  def move(pot, amount, out: false)
    service.move_pot_money(v1::MovePotMoneyRequest.new(idempotency:, wallet_id:, pot_id: pot.id, amount: money(amount), out:),
                           nil).pot
  end

  def code
    yield
  rescue GRPC::BadStatus => e
    e.metadata["error-code"]
  end

  it "opens, fills, changes, reads and closes a pot" do
    pot = create(goal_minor: 2_000, target_on: (Date.today + 30).iso8601, first_minor: 500)
    expect(pot).to have_attributes(balance: money(500), goal: money(2_000), goal_reached: false, closed: false)
    expect(move(pot, 1_500)).to have_attributes(balance: money(2_000), goal_reached: true)
    move(pot, 200, out: true)

    changed = service.update_pot(v1::UpdatePotRequest.new(wallet_id:, pot_id: pot.id, name: "Porto"), nil).pot
    expect(changed).to have_attributes(name: "Porto", goal: nil, target_on: "", goal_reached: false)
    page = service.get_pot(v1::GetPotRequest.new(wallet_id:, pot_id: pot.id, limit: 2), nil)
    expect(page.moves.map { it.amount.amount_minor }).to eq([-200, 1_500])
    expect(page.next_cursor).not_to be_empty

    closed = service.close_pot(v1::ClosePotRequest.new(idempotency:, wallet_id:, pot_id: pot.id), nil).pot
    expect(closed).to have_attributes(closed: true, balance: money(0))
  end

  it "sets, reports and stops round-ups" do
    pot = create
    on = service.set_round_ups(v1::SetRoundUpsRequest.new(wallet_id:, pot_id: pot.id, multiple: 2), nil).round_ups
    expect(on).to have_attributes(pot_id: pot.id, multiple: 2, waiting: money(0))
    listed = service.list_pots(v1::ListPotsRequest.new(wallet_id:), nil)
    expect(listed).to have_attributes(total: money(0), round_ups: on, pots: [have_attributes(name: "Lisbon")])
    expect(service.move_round_ups(v1::MoveRoundUpsRequest.new(idempotency:, wallet_id:), nil).round_ups).to eq(on)
    expect(service.turn_off_round_ups(v1::TurnOffRoundUpsRequest.new(wallet_id:), nil).round_ups).to be_nil
    expect(service.run_round_ups(v1::RunRoundUpsRequest.new(limit: 1), nil).looked_at).to be <= 1
  end

  it "names what went wrong" do
    pot = create
    expect(code { move(pot, 5_001) }).to eq("insufficient_funds")
    expect(code { move(v1::Pot.new(id: SecureRandom.uuid), 1) }).to eq("resource_missing")
    expect(code { create(goal_minor: -1) }).to eq("parameter_invalid")
    service.close_pot(v1::ClosePotRequest.new(idempotency:, wallet_id:, pot_id: pot.id), nil)
    expect(code { move(pot, 1) }).to eq("pot_closed")
  end
end
