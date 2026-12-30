# frozen_string_literal: true

# A shop may only move when everything about it is known to move, to stay at
# home, or to stand in the way. So a new table about shops has to be named.
RSpec.describe Placement::Catalog, :db do
  let(:named) { described_class::TABLES.map(&:name) + described_class::AT_HOME + described_class::BLOCKING.keys }

  def tables_with(column)
    db[Sequel[:information_schema][:columns]].join(Sequel[:information_schema][:tables], %i[table_schema table_name])
                                             .where(column_name: column, table_type: "BASE TABLE")
                                             .select_map([Sequel[:columns][:table_schema], Sequel[:columns][:table_name]])
                                             .map { it.join(".") }
  end

  it "names every table with a merchant_id" do
    expect(tables_with("merchant_id") - named).to eq([])
  end

  it "names only tables that exist, once" do
    every = db[Sequel[:information_schema][:tables]].select_map(%i[table_schema table_name]).map { it.join(".") }
    expect(named - every).to eq([])
    expect(named.tally.select { |_, times| times > 1 }).to eq({})
  end

  it "knows the primary key of every table it copies" do
    keys = described_class::TABLES.to_h do |table|
      [table.name, db["SELECT a.attname FROM pg_index i, unnest(i.indkey) WITH ORDINALITY AS k(num, pos), pg_attribute a " \
                      "WHERE i.indrelid = ?::regclass AND i.indisprimary AND a.attrelid = i.indrelid AND a.attnum = k.num " \
                      "ORDER BY k.pos", table.name].select_map(:attname).map(&:to_sym)]
    end
    expect(keys).to eq(described_class::TABLES.to_h { [it.name, it.key] })
  end
end
