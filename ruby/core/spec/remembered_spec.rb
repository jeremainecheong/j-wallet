# frozen_string_literal: true

# Here and not in the gem, because it needs the database.
RSpec.describe Jwallet::Shared::Remembered, :db do
  let(:bulk) { Jwallet::Shared::Bulk }
  let(:table) { Sequel[:public][:remembered_spec] }

  let(:admin) { Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL")) }

  before do
    skip "ADMIN_DATABASE_URL is not set" if ENV["ADMIN_DATABASE_URL"].to_s.empty?
    admin.run("CREATE TABLE IF NOT EXISTS public.remembered_spec (id INT8 PRIMARY KEY, words STRING, at TIMESTAMPTZ)")
    admin.run("GRANT ALL ON public.remembered_spec TO ruby_core")
  end

  after do
    next if ENV["ADMIN_DATABASE_URL"].to_s.empty?

    admin.run("DROP TABLE public.remembered_spec")
    admin.disconnect
  end

  def add(rows) = bulk.run_together(db, [bulk.insert_sql(db, table, { id: "INT8", words: "STRING" }, rows)])
  def stored = bulk.read(db, rows: bulk::Reading.of("SELECT * FROM public.remembered_spec ORDER BY id")).fetch(:rows)

  it "sends any text through unchanged, and gives values as a dataset does" do
    texts = ["it's", "''", "'{1}'::INT8[]", '{"a": "\\"b\\""}', "$1", "", "NULL", nil, "back\\slash", "line\nbreak", "ü 漢字"]
    add(texts.each_with_index.map { |text, i| [i, text] })

    expect(stored.map { it[:words] }).to eq(texts)
    expect(stored).to eq(db[table].order(:id).all)
    types = "SELECT 1::INT2 AS a, 2.5::FLOAT8 AS b, true AS c, 1.25::DECIMAL AS d, " \
            "'2026-01-02 03:04:05.123456+00'::TIMESTAMPTZ AS e"
    expect(bulk.read(db, row: bulk::Reading.of(types))).to eq(row: db.fetch(types).all)
    expect(bulk.read(db, row: bulk::Reading.of(types, plain: true))).to eq(row: db.fetch(types).map(&:values))
  end

  it "takes out only the arrays, so that the same statement has the same text however many rows it has" do
    row = [1, "it's"]
    texts = [1, 50].map { |n| described_class.take_apart(bulk.array(db, row * n, "STRING")) }

    expect(texts.map { it[0, 2] }.uniq.size).to eq(1)
    expect(described_class.take_apart("SELECT 'a ''{1}''::INT8[]', '{1}'::INT8[]")[1..])
      .to eq(["SELECT 'a ''{1}''::INT8[]', $1::INT8[]", ["{1}"]])
  end

  it "raises what Sequel would, and leaves the connection fit for more" do
    add([[1, "one"]])

    expect { add([[1, "again"]]) }.to raise_error(Sequel::UniqueConstraintViolation)
    expect { bulk.read(db, a: bulk::Reading.of("SELECT nothing FROM nowhere")) }.to raise_error(Sequel::DatabaseError)
    expect { db.transaction { add([[2, "two"], [1, "again"]]) } }.to raise_error(Sequel::UniqueConstraintViolation)
    expect(stored.map { it[:id] }).to eq([1])
  end

  # A release changes tables while the version before it is still running.
  it "plans again when a table has changed, also in the middle of a transaction" do
    add([[1, "one"]])
    stored
    admin.run("ALTER TABLE public.remembered_spec ADD COLUMN more INT8 DEFAULT 7")
    expect(stored.map { it[:more] }).to eq([7])

    admin.run("ALTER TABLE public.remembered_spec DROP COLUMN more")
    seen = Jwallet::Shared::Db.transaction(db) do
      add([[2, "two"]])
      stored
    end
    expect(seen.map(&:keys).uniq).to eq([%i[id words at]])
    expect(stored.size).to eq(2)
  end
end
