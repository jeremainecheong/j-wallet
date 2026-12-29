# frozen_string_literal: true

# Selling at one of several tills, by someone who typed their PIN.
RSpec.describe Till, :db do
  let(:merchant) { new_merchant }
  let(:harbour) { Locations.save(db, merchant_id: merchant, name: "Harbour", address: "1 Quay")[:id] }
  let(:front) { register("Front", harbour) }

  def register(name, location_id, **) = Till::Registers.save(db, merchant_id: merchant, name:, location_id:, **)
  def look(**) = Till::Place.look(db, merchant_id: merchant, **)

  def ring_up(key: SecureRandom.uuid, **at)
    id = Till::Sales.create(db, actor: "spec", key:, merchant_id: merchant, lines: [{ name: "Tea", price: 300, quantity: 1 }],
                                subtotal: 300, at:)
    Till::Sales.find!(db, merchant_id: merchant, id:)
  end

  def pay(sale)
    order = Till::Sales.open_order(db, code: sale[:code], tip: 0, total: sale[:subtotal])
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id],
                                 wallet_id: new_wallet(balance: 100_00))
    order
  end

  def wren(**) = Staff.save(db, merchant_id: merchant, name: "Wren", pin: "4821", **)
  def pin_in(person, **) = Staff.sign_in(db, merchant_id: merchant, id: person[:id], pin: "4821", **).last
  def closed(code) = raise_error(Till::SaleClosed) { expect(it.code).to eq(code) }

  it "sells without tills or staff as before" do
    expect(look).to include(registers: [], register: nil, staff: [], person: nil, clock: false)
    expect(ring_up).to include(register_id: nil, staff_id: nil, location_name: nil)
  end

  it "takes the only till for granted, and asks once there are two" do
    front
    expect(look[:register][:id]).to eq(front[:id])
    sale = ring_up
    expect(sale).to include(register_name: "Front", location_name: "Harbour", location_address: "1 Quay")
    expect(pay(sale)[:location_id]).to eq(harbour)
    register("Back", harbour)
    expect(look[:register]).to be_nil
    expect { ring_up }.to closed("till_not_chosen")
    expect(ring_up(register_id: front[:id])[:register_id]).to eq(front[:id])
  end

  it "does not sell at a till that is gone or somebody else's" do
    front
    back = register("Back", harbour)
    Till::Registers.close(db, merchant_id: merchant, id: back[:id])
    [back[:id], SecureRandom.uuid, "x"].each { |register_id| expect { ring_up(register_id:) }.to closed("till_not_chosen") }
    Locations.close(db, merchant_id: merchant, id: harbour)
    expect(look[:registers]).to be_empty
  end

  it "keeps names apart within a place, and wants a place when there are some" do
    front
    expect { register("front", harbour) }.to raise_error(described_class::InvalidRequest)
    expect(register("Front desk", harbour, id: front[:id])).to include(id: front[:id], name: "Front desk")
    expect { register("Van", nil) }.to raise_error(described_class::InvalidRequest)
    theirs = Locations.save(db, merchant_id: new_merchant, name: "Theirs")[:id]
    expect { register("Van", theirs) }.to raise_error(Locations::NotFound)
    expect { Till::Registers.close(db, merchant_id: new_merchant, id: front[:id]) }.to raise_error(described_class::NotFound)
  end

  it "asks who sells once the shop has staff" do
    person = wren(location_ids: [harbour])
    expect { ring_up(register_id: front[:id]) }.to closed("till_staff_needed")
    token = pin_in(person, location_id: harbour)
    expect(look(staff_token: token)).to include(person: include(name: "Wren"), staff: [include(name: "Wren")])
    key = SecureRandom.uuid
    sale = ring_up(key:, staff_token: token)
    expect(sale[:staff_id]).to eq(person[:id])
    Staff.sign_out(db, token:)
    expect(ring_up(key:, staff_token: token)[:id]).to eq(sale[:id])
    stall = Locations.save(db, merchant_id: merchant, name: "Stall")[:id]
    elsewhere = register("Till 1", stall)
    expect { ring_up(register_id: elsewhere[:id], staff_token: pin_in(person)) }.to closed("till_staff_needed")
  end

  it "adds up the day by who stood at the till" do
    person = wren
    pay(ring_up(staff_token: pin_in(person)))
    now = Time.now
    day = Till::Day.summary(db, merchant_id: merchant, from: now - 60, to: now + 60)
    expect(day[:people]).to eq([{ staff_id: person[:id], sales: 1, amount: 300, tips: 0 }])
  end
end
