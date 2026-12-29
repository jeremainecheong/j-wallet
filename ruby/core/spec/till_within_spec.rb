# frozen_string_literal: true

# What somebody who is kept to some of a shop's locations can reach.
RSpec.describe Till, :db do
  let(:merchant) { new_merchant }
  let(:shop) { { merchant_id: merchant } }
  let(:harbour) { Locations.save(db, **shop, name: "Harbour")[:id] }
  let(:mill) { Locations.save(db, **shop, name: "Mill Lane")[:id] }
  let!(:here) { register(harbour) }
  let!(:there) { register(mill) }
  let(:today) { { from: Time.now - 3_600, to: Time.now + 3_600 } }

  def register(location_id) = Till::Registers.save(db, **shop, name: "Till 1", location_id:)[:id]
  def closed(code) = raise_error(Till::SaleClosed) { expect(it.code).to eq(code) }
  def elsewhere = raise_error(Staff::Refused) { expect(it.code).to eq("staff_elsewhere") }

  def ring_up(**at)
    Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, **shop, subtotal: 500, at:,
                           lines: [{ name: "Tea", price: 500, quantity: 1 }])
  end

  def sold(register_id)
    id = ring_up(register_id:)
    order = Till::Sales.open_order(db, code: Till::Sales.find!(db, **shop, id:)[:code], tip: 0, total: 500)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id],
                                 wallet_id: new_wallet(balance: 5_000))
    id
  end

  it "sells only at their tills" do
    expect(Till::Place.look(db, **shop,
within: [harbour])).to include(registers: [include(id: here)], register: include(id: here))
    expect(Till::Sales.find!(db, **shop, id: ring_up(within: [harbour]))[:register_id]).to eq(here)
    expect { ring_up(register_id: there, within: [harbour]) }.to closed("till_not_chosen")
    [[], [SecureRandom.uuid]].each { |within| expect { ring_up(within:) }.to closed("till_not_here") }
    expect { Till::Place.look(db, **shop, within: []) }.to closed("till_not_here")
  end

  it "shows only their sales, and cancels no others" do
    mine = sold(here)
    other = sold(there)
    waiting = ring_up(register_id: there)
    expect(Till::Sales.list(db, **shop, within: [harbour]).first.map { it[:id] }).to eq([mine])
    expect(Till::Sales.list(db, **shop, within: []).first).to be_empty
    [other, waiting].each do |id|
      expect { Till::Sales.find!(db, **shop, id:, within: [harbour]) }.to raise_error(Till::NotFound)
      expect { Till::Sales.cancel(db, **shop, id:, within: [harbour]) }.to raise_error(Till::NotFound)
    end
    expect(Till::Sales.status(Till::Sales.find!(db, **shop, id: waiting))).to eq("WAITING")
  end

  it "adds up only their tills, whatever else is asked for" do
    [here, here, there].each { sold(it) }
    day = ->(**which) { Till::Day.summary(db, **shop, **today, within: [harbour], **which)[:sales] }
    expect([day[], day[location_id: harbour], day[location_id: mill], day[register_id: there]]).to eq([2, 2, 0, 0])
    expect(Till::People.summary(db, **shop, **today, within: [harbour])).to match([include(sales: 2)])
    expect(Till::People.summary(db, **shop, **today, within: [harbour], location_id: mill)).to be_empty
  end

  it "closes and shows only their tills' days" do
    [here, there].each { sold(it) }
    close = lambda do |register_id, within = nil, id = SecureRandom.uuid|
      Till::Closings.create(db, id:, **shop, at: { register_id:, within: })
    end
    expect { close[there, [harbour]] }.to closed("till_not_chosen")
    mine = close[here, [harbour]]
    other = close[there]
    expect { close[here, [harbour], other[:id]] }.to raise_error(Till::NotFound)
    expect(Till::Closings.list(db, **shop, within: [harbour]).first.map { it[:id] }).to eq([mine[:id]])
    expect(Till::Closings.list(db, **shop, within: [harbour], register_id: there).first).to be_empty
    expect { Till::Closings.find!(db, **shop, id: other[:id], within: [harbour]) }.to raise_error(Till::NotFound)
  end

  describe Staff do
    def person(name, *location_ids) = described_class.save(db, **shop, name:, pin: "4821", location_ids:)
    def save(within: [harbour], **) = described_class.save(db, **shop, name: "Wren", pin: "1111", within:, **)

    it "lets a manager see who works there, and change only people who work nowhere else" do
      wren = person("Wren", harbour)
      both = person("Both", harbour, mill)
      anywhere = person("Everywhere")
      other = person("Other", mill)
      expect(described_class.list(db, **shop, within: [harbour]).map { it[:name] }).to eq(%w[Both Everywhere Wren])
      expect(save(id: wren[:id], location_ids: [harbour])[:location_ids]).to eq([harbour])
      expect(save(location_ids: [harbour])[:location_ids]).to eq([harbour])
      [both, anywhere, other].each do |one|
        expect { save(id: one[:id], location_ids: [harbour]) }.to elsewhere
        expect { described_class.remove(db, **shop, id: one[:id], within: [harbour]) }.to elsewhere
      end
      [[], [mill], [harbour, mill]].each { |location_ids| expect { save(location_ids:) }.to elsewhere }
      expect(described_class.remove(db, **shop, id: wren[:id], within: [harbour])[:id]).to eq(wren[:id])
    end

    it "lets a manager correct only the hours worked there" do
      wren = person("Wren")
      stranger = person("Other", mill)
      times = { started_at: Time.now - 600, ended_at: Time.now - 300, changed_by: nil }
      shift = ->(**which) { Staff::Shifts.save(db, **shop, **times, staff_id: wren[:id], location_id: harbour, **which) }
      theirs = shift[location_id: mill]
      expect { shift[id: theirs[:id], within: [harbour]] }.to raise_error(Staff::NotFound)
      expect { Staff::Shifts.delete(db, **shop, id: theirs[:id], within: [harbour]) }.to raise_error(Staff::NotFound)
      Staff::Shifts.delete(db, **shop, id: theirs[:id])
      expect { shift[location_id: mill, within: [harbour]] }.to raise_error(Staff::InvalidRequest)
      expect { shift[staff_id: stranger[:id], within: [harbour]] }.to raise_error(Staff::NotFound)
      own = shift[within: [harbour]]
      expect(Staff::Shifts.list(db, **shop, **today, within: [harbour]).map { it[:id] }).to eq([own[:id]])
      expect(Staff::Shifts.list(db, **shop, **today, within: [mill])).to be_empty
    end
  end
end
