# frozen_string_literal: true

# Here and not in the gem, because it needs the database.
RSpec.describe Jwallet::Shared::PlannedOnce, :db do
  let(:id) { SecureRandom.uuid }

  def take_apart(sql) = described_class.take_apart(sql)
  def prepared(like) = db["SELECT count(*) FROM pg_prepared_statements WHERE statement LIKE ?", like].get(:count)

  # Everything here is about what one connection remembers.
  around { |example| db.synchronize { example.run } }

  describe ".take_apart" do
    it "takes out ids, times and JSON, and leaves the words that choose an index" do
      sql = "SELECT * FROM t WHERE id = '#{id}' AND status = 'SUCCEEDED' AND at > '2026-01-02 03:04:05.000000+0000'"

      expect(take_apart(sql)).to eq(
        ["SELECT * FROM t WHERE id = $1 AND status = 'SUCCEEDED' AND at > $2", [id, "2026-01-02 03:04:05.000000+0000"]]
      )
      expect(take_apart(%(INSERT INTO t VALUES ('{"a": "it''s"}'::JSONB))).last).to eq(['{"a": "it\'s"}'])
    end

    it "is not misled by a quote in a comment, a name or an escaped string" do
      [
        "SELECT 1 -- the shop's '#{id}'\n", "SELECT 1 /* don't '#{id}' */", %(SELECT 1 AS "it's '#{id}'"),
        "SELECT E'it\\'s #{id}'", "SELECT 'plain', 1"
      ].each { |sql| expect(take_apart(sql)).to be_nil }
    end

    it "leaves everything but reading and writing rows alone" do
      expect(take_apart("SET x = '#{id}'")).to be_nil
      expect(take_apart("EXPLAIN SELECT '#{id}'")).to be_nil
    end
  end

  it "prepares a query the second time it is asked, and gives the same rows" do
    mark = "m#{SecureRandom.hex(4)}"
    ids = Array.new(4) { SecureRandom.uuid }
    rows = ids.map { |one| db.fetch("SELECT '#{one}'::UUID AS id, '#{mark}' AS mark, 1::INT8 AS n").first }

    expect(rows).to eq(ids.map { { id: it, mark:, n: 1 } })
    expect(prepared("%#{mark}%")).to eq(1)
  end

  it "keeps only the first few of the statements that differ in a word, a number or how many rows they name" do
    mark = "m#{SecureRandom.hex(4)}"
    ask = ->(sql) { 2.times { db.fetch(sql).all } }
    20.times { |n| ask.call("SELECT '#{id}'::UUID AS id, #{n}.5 AS #{mark}_took") }
    20.times { |n| ask.call("SELECT '#{id}'::UUID AS id, '#{"it''s " * n}' AS #{mark}_said") }
    20.times do |n|
      rows = (["('#{id}'::UUID, #{n})"] * (n + 1)).join(", ")
      ask.call("SELECT id AS #{mark}_rows FROM (VALUES #{rows}) AS v (id, n)")
    end

    expect([prepared("%#{mark}_took%"), prepared("%#{mark}_said%"), prepared("%#{mark}_rows%")]).to eq([8, 8, 8])
    expect(db.fetch("SELECT '#{id}'::UUID AS id, 77 AS #{mark}_took").first).to include(id:)
  end

  it "sends a query as it always was when the database cannot tell the type of a value" do
    ids = Array.new(3) { SecureRandom.uuid }

    # A typed literal cannot be a placeholder.
    expect(ids.map { |one| db.fetch("SELECT UUID '#{one}' AS id").first[:id] }).to eq(ids)
  end

  it "runs a transaction again when that shows only inside it" do
    mark = "m#{SecureRandom.hex(4)}"
    read = -> { db.fetch("SELECT UUID '#{id}' AS id, '#{mark}' AS mark").first[:id] }
    read.call
    runs = 0

    expect(Jwallet::Shared::Db.transaction(db) { (runs += 1) && read.call }).to eq(id)
    expect(runs).to eq(2)
  end

  it "keeps no more statements than it may" do
    stub_const("#{described_class}::MOST", 5)
    mark = "m#{SecureRandom.hex(4)}"
    8.times { |n| 2.times { db.fetch("SELECT '#{id}'::UUID AS id, '#{mark}' AS c#{n}").first } }

    expect(prepared("%#{mark}%")).to be <= 5
  end

  it "goes on after a table changed" do
    skip "ADMIN_DATABASE_URL is not set" if ENV["ADMIN_DATABASE_URL"].to_s.empty?
    admin = Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL"))
    admin.run("CREATE TABLE public.planned_once_spec (id UUID PRIMARY KEY)")
    admin.run("GRANT ALL ON public.planned_once_spec TO ruby_core")
    admin.run("INSERT INTO public.planned_once_spec VALUES ('#{id}')")
    read = -> { db.fetch("SELECT * FROM public.planned_once_spec WHERE id = '#{id}'").first }
    3.times { read.call }
    admin.run("ALTER TABLE public.planned_once_spec ADD COLUMN words STRING")

    expect(read.call).to eq(id:, words: nil)
    expect(Jwallet::Shared::Db.transaction(db) { read.call }).to eq(id:, words: nil)
  ensure
    admin&.run("DROP TABLE IF EXISTS public.planned_once_spec")
    admin&.disconnect
  end
end
