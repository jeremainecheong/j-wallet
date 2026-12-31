# frozen_string_literal: true

RSpec.describe Jwallet::Ops::Queries::Risk, :db do
  subject(:risk) { described_class.new(ops_db) }

  let(:buyer_id) { uuid }

  after do
    admin[described_class::REVIEWS].where(buyer_id:).delete
    admin[described_class::CHECKS].where(buyer_id:).delete
  end

  def check(**attrs)
    row = { id: uuid, operation: "transfer", action: "ALLOW", enforced: true, score: 0, amount: 5_000, currency: "USD",
            buyer_id: }
    admin[described_class::CHECKS].insert_select(row.merge(attrs))
  end

  def review(status: "OPEN", ago: 60, **attrs)
    found = check(action: "HOLD", score: 80, signals: Sequel.pg_jsonb({ "amount" => 5_000 }), created_at: Time.now - ago, **attrs)
    reasons = Sequel.pg_jsonb([{ "rule" => "racing", "points" => 80, "text" => "20 payments in 10 minutes" }])
    admin[described_class::REVIEWS].insert_select(id: uuid, assessment_id: found[:id], operation: "transfer", subject: uuid,
                                                  status:,
                                                  score: 80, reasons:, amount: 5_000, currency: "USD", buyer_id:,
                                                  created_at: Time.now - ago)
  end

  def query(text, **variables)
    context = { queries: Jwallet::Ops::QuerySet.new { ops_db }, now: Time.now }
    Jwallet::Ops::Schema.execute(text, variables: variables.transform_keys(&:to_s), context:).to_h
  end

  it "lists what waits, the longest first, and what is settled apart" do
    newer = review(ago: 60)
    older = review(ago: 600)
    settled = review(status: "DECLINED")
    not_charged_yet = review(status: "WAITING")
    mine = ->(view) { risk.reviews(view:, limit: 200).select { it[:buyer_id] == buyer_id }.map { it[:id] } }
    expect(mine["OPEN"]).to eq([older[:id], newer[:id]])
    expect(mine["SETTLED"]).to eq([settled[:id]])
    expect(mine["OPEN"] + mine["SETTLED"]).not_to include(not_charged_yet[:id])
    expect(risk.summary[:waiting]).to be >= 2
  end

  it "shows one with its reasons, its facts and what came before it" do
    before = check(created_at: Time.now - 3_600, outcome: "DECLINED")
    found = review(card_key: "pm_1")
    result = query(<<~GRAPHQL, id: found[:id])
      query($id: ID!) {
        riskReview(id: $id) { status reasons { text points } signals rememberable earlier { id outcome amountMinor } }
      }
    GRAPHQL
    expect(result.dig("data", "riskReview")).to eq(
      "status" => "OPEN", "reasons" => [{ "text" => "20 payments in 10 minutes", "points" => 80 }],
      "signals" => { "amount" => 5_000 },
      "rememberable" => %w[buyer card], "earlier" => [{ "id" => before[:id], "outcome" => "DECLINED", "amountMinor" => "5000" }]
    )
    expect(risk.review("not-a-uuid")).to be_nil
  end

  it "does not say that somebody was kept waiting by checks that only watched" do
    before = risk.summary
    check(action: "HOLD", enforced: false, created_at: Time.now)
    check(action: "HOLD", created_at: Time.now)
    check(action: "BLOCK", enforced: false, created_at: Time.now)
    after = risk.summary
    expect(%i[checked held stopped].map { after[it] - before[it] }).to eq([3, 1, 0])
  end

  it "shows what was seen across payments while it counts, and for a day" do
    findings = described_class::FINDINGS
    found = lambda do |value, seen:, ends:|
      admin[findings].insert(pattern: "passed_along", kind: "buyer", value:, first_at: Time.now - seen, seen_at: Time.now - seen,
                             expires_at: Time.now + ends, evidence: Sequel.pg_jsonb({ "transfers" => 3 }))
    end
    still, ended, old = Array.new(3) { uuid }
    found.call(still, seen: 100_000, ends: 60)
    found.call(ended, seen: 600, ends: -60)
    found.call(old, seen: 100_000, ends: -60)
    rows = query("{ riskFindings { id pattern kind buyerId evidence seenAt expiresAt } }").dig("data", "riskFindings")
    mine = rows.select { [still, ended, old].include?(it["buyerId"]) }
    expect(mine.map { it["buyerId"] }).to eq([ended, still])
    expect(mine.first).to include("id" => "passed_along:buyer:#{ended}", "evidence" => { "transfers" => 3 })
  ensure
    admin[findings].where(value: [still, ended, old]).delete
  end

  it "answers everything else the pages ask" do
    result = query("{ riskSummary { waiting checked held stopped degraded oldestWaitingAt } riskEntries { id value } " \
                   "riskRules { id name conditions } riskReviews(view: SETTLED) { id merchantName } }")
    expect(result["errors"]).to be_nil
  end
end
