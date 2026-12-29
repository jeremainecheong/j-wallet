# frozen_string_literal: true

RSpec.describe Jwallet::Ops::Queries::ReconExceptions, :db do
  subject(:recon) { described_class.new(ops_db) }

  let(:run) { recon_run(stats: Sequel.pg_jsonb({ "matched" => 10, "gil_enabled" => false })) }

  def ids(rows) = rows.map { |r| r[:id] }

  it "lists open exceptions oldest first, with value, owner and evidence" do
    newer = recon_exception(run_id: run[:id], opened_at: Time.now - 3600, owner: "finance")
    older = recon_exception(run_id: run[:id], opened_at: Time.now - (5 * 86_400), kind: "mismatch",
                            detail: Sequel.pg_jsonb({ "expected_amount" => 1_000, "actual_amount" => 990 }))
    recon_exception(run_id: run[:id], resolved_at: Time.now, resolution: "matched_later")

    rows = recon.list.select { |r| [newer[:id], older[:id]].include?(r[:id]) }
    expect(ids(rows)).to eq([older[:id], newer[:id]])
    expect(rows.last).to include(owner: "finance", amount_minor: 1_000, currency: "USD", source: "capture")
    expect(rows.first[:detail]).to eq("expected_amount" => 1_000, "actual_amount" => 990)
  end

  it "filters by status, kind, owner and currency" do
    owner = "ops-spec-#{uuid[0, 8]}"
    open_usd = recon_exception(run_id: run[:id], kind: "missing_external", owner:)
    open_eur = recon_exception(run_id: run[:id], currency: "EUR")
    resolved = recon_exception(run_id: run[:id], resolved_at: Time.now, resolution: "written_off", resolved_by: "jc")

    expect(ids(recon.list(kind: "missing_external"))).to include(open_usd[:id])
    expect(ids(recon.list(kind: "missing_external"))).not_to include(open_eur[:id])
    expect(ids(recon.list(owner:))).to eq([open_usd[:id]])
    expect(ids(recon.list(currency: "EUR"))).to include(open_eur[:id])
    expect(ids(recon.list(status: "resolved"))).to include(resolved[:id])
    expect(ids(recon.list)).not_to include(resolved[:id])
    expect(ids(recon.list(status: "all"))).to include(open_usd[:id], resolved[:id])
    expect { recon.list(status: "nope") }.to raise_error(ArgumentError)
  end

  it "summarises open value by kind and by age bucket, counting refunds as positive value" do
    before = recon.summary
    recon_exception(run_id: run[:id], amount_minor: 1_000, opened_at: Time.now - 60)
    recon_exception(run_id: run[:id], amount_minor: -250, opened_at: Time.now - (2 * 86_400), source: "refund")
    recon_exception(run_id: run[:id], amount_minor: 4_000, opened_at: Time.now - (10 * 86_400))
    recon_exception(run_id: run[:id], amount_minor: 9_999, resolved_at: Time.now)

    after = recon.summary
    delta = lambda do |section, match, field|
      pick = ->(s) { s[section].find { |r| match.all? { |k, v| r[k] == v } }&.fetch(field) || 0 }
      pick.call(after) - pick.call(before)
    end

    expect(delta.call(:by_kind, { currency: "USD", kind: "missing_internal" }, :count)).to eq(3)
    expect(delta.call(:by_kind, { currency: "USD", kind: "missing_internal" }, :value_minor)).to eq(5_250)
    expect(delta.call(:by_age, { currency: "USD", bucket: "lt_1d" }, :value_minor)).to eq(1_000)
    expect(delta.call(:by_age, { currency: "USD", bucket: "d1_3" }, :value_minor)).to eq(250)
    expect(delta.call(:by_age, { currency: "USD", bucket: "gt_7d" }, :value_minor)).to eq(4_000)
    buckets = after[:by_age].map { |r| r[:bucket] }.uniq
    expect(buckets).to eq(buckets.sort_by { |b| described_class::BUCKET_ORDER.index(b) })
    expect(after[:oldest_opened_at]).to be <= Time.now - (10 * 86_400)
  end

  it "summarises findings that have no currency, such as a drifting balance, beside those that do" do
    recon_exception(run_id: run[:id], amount_minor: 1_000, opened_at: Time.now - 60)
    recon_exception(run_id: run[:id], kind: "drift", source: nil, amount_minor: nil, currency: nil, opened_at: Time.now - 60)

    today = recon.summary[:by_age].select { |row| row[:bucket] == "lt_1d" }
    expect(today.map { |row| row[:currency] }).to include(nil, "USD")
  end

  it "lists runs newest first with their stats" do
    old = recon_run(created_at: Time.now - 7200)
    run
    rows = recon.runs.select { |r| [old[:id], run[:id]].include?(r[:id]) }
    expect(ids(rows)).to eq([run[:id], old[:id]])
    expect(rows.first[:stats]).to eq("matched" => 10, "gil_enabled" => false)
  end
end
