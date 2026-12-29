# frozen_string_literal: true

RSpec.describe Staff, :db do
  let(:merchant) { new_merchant }
  let(:harbour) { Locations.save(db, merchant_id: merchant, name: "Harbour")[:id] }
  let(:market) { Locations.save(db, merchant_id: merchant, name: "Market")[:id] }
  let(:wren) { hire("Wren") }

  def hire(name, **) = described_class.save(db, merchant_id: merchant, name:, pin: "4821", **)
  def sign_in(person, pin: "4821", **) = described_class.sign_in(db, merchant_id: merchant, id: person[:id], pin:, **)
  def at_till(token, merchant_id: merchant, **) = described_class.at_till(db, merchant_id:, token:, **)
  def refused(code) = raise_error(described_class::Refused) { expect(it.code).to eq(code) }

  it "keeps people by name, with where they work" do
    hire("Iris", location_ids: [harbour, harbour])
    wren
    expect(described_class.list(db, merchant_id: merchant).map { [it[:name], it[:location_ids]] })
      .to eq([["Iris", [harbour]], ["Wren", []]])
    expect(described_class.list(db, merchant_id: merchant, location_id: market).map { it[:name] }).to eq(["Wren"])
    expect(described_class.used?(db, merchant_id: new_merchant)).to be(false)
  end

  it "adds somebody, and a till, when the database asks for the work to be done again" do
    place = harbour
    conflicts = []
    allow(db).to receive(:transaction).and_wrap_original do |original, *args, &work|
      next original.call(*args, &work) if db.in_transaction? || !conflicts.shift

      original.call(*args) { work.call && raise(Sequel::SerializationFailure, "restart transaction") }
    end
    conflicts << true
    expect(hire("Iris", location_ids: [place])).to include(name: "Iris")
    conflicts << true
    expect(Till::Registers.save(db, merchant_id: merchant, name: "Back", location_id: place)).to include(name: "Back")
    expect(conflicts).to be_empty
    expect(described_class.list(db, merchant_id: merchant).map { it[:location_ids] }).to eq([[place]])
  end

  it "refuses what makes no sense" do
    [["", "1234"], ["x" * 61, "1234"], ["Wren", ""], ["Wren", "12a4"], ["Wren", "12345"], ["Wren", "1234\n"]].each do |name, pin|
      expect { described_class.save(db, merchant_id: merchant, name:, pin:) }.to raise_error(described_class::InvalidRequest)
    end
    theirs = Locations.save(db, merchant_id: new_merchant, name: "Theirs")[:id]
    expect { hire("Wren", location_ids: [theirs]) }.to raise_error(Locations::NotFound)
    expect { described_class.remove(db, merchant_id: new_merchant, id: wren[:id]) }.to raise_error(described_class::NotFound)
    expect { described_class.sign_in(db, merchant_id: new_merchant, id: wren[:id], pin: "4821") }
      .to raise_error(described_class::NotFound)
  end

  it "knows who typed their PIN, until they leave the till" do
    person, token = sign_in(wren)
    expect(person[:name]).to eq("Wren")
    expect(at_till(token)).to include(id: wren[:id])
    expect([at_till("stf_nobody"), at_till(nil), at_till(token, merchant_id: new_merchant)]).to eq([nil, nil, nil])
    described_class.sign_out(db, token:)
    expect(at_till(token)).to be_nil
  end

  it "ends every till's sign-in with a new PIN, and keeps them through a new name" do
    _, token = sign_in(wren)
    described_class.save(db, merchant_id: merchant, id: wren[:id], name: "Wren A.")
    expect(at_till(token)[:name]).to eq("Wren A.")
    described_class.save(db, merchant_id: merchant, id: wren[:id], name: "Wren A.", pin: "1111")
    expect(at_till(token)).to be_nil
    expect { sign_in(wren) }.to refused("staff_pin_wrong")
  end

  it "forgets those who leave, but not their name" do
    _, token = sign_in(wren)
    described_class.remove(db, merchant_id: merchant, id: wren[:id])
    expect([at_till(token), described_class.list(db, merchant_id: merchant)]).to eq([nil, []])
    expect(described_class.names(db, [wren[:id]])).to eq(wren[:id] => "Wren")
  end

  it "lets people work only where they do" do
    iris = hire("Iris", location_ids: [harbour])
    expect { sign_in(iris, location_id: market) }.to refused("staff_elsewhere")
    _, token = sign_in(iris, location_id: harbour)
    expect([at_till(token, location_id: harbour)&.fetch(:name), at_till(token, location_id: market)]).to eq(["Iris", nil])
  end

  it "makes guessing a PIN hopeless" do
    4.times { expect { sign_in(wren, pin: "0000") }.to refused("staff_pin_wrong") }
    expect { sign_in(wren, pin: "0000") }.to refused("staff_pin_wait")
    expect { sign_in(wren) }.to refused("staff_pin_wait")
    db[described_class::TABLE].where(id: wren[:id]).update(pin_wait: Time.now - 1, pin_misses: 19)
    expect { sign_in(wren, pin: "0000") }.to refused("staff_pin_locked")
    expect { sign_in(wren) }.to refused("staff_pin_locked")
    described_class.save(db, merchant_id: merchant, id: wren[:id], name: "Wren", pin: "2222")
    expect(sign_in(wren, pin: "2222").first[:name]).to eq("Wren")
  end
end
