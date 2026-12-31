# frozen_string_literal: true

RSpec.describe StatusPage, :db do
  # One history for the whole platform, and core may not delete from it: each
  # example starts from a page where everything is fine and nothing is open.
  before do
    round # the very first check of a database has nothing to measure from
    db[StatusPage::STATES].update(level: "OPERATIONAL", reading: "OPERATIONAL", streak: 9, checked_at: ago(60))
    db[StatusPage::DAYS].update(operational_secs: 0, degraded_secs: 0, outage_secs: 0)
    db[StatusPage::INCIDENTS].where(resolved_at: nil).update(stage: "RESOLVED", resolved_at: Sequel::CURRENT_TIMESTAMP)
  end

  let(:operator) { staff("OPERATOR") }

  def ago(seconds) = Sequel.lit("now() - ?::INTERVAL", "#{seconds} seconds")

  def staff(role)
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role:, actor: "spec")["operator_id"]
    Operators.open_session(db, operator_id: id, via: "spec").fetch("token")
  end

  # One round a minute, with only these parts in trouble.
  def checks(times, **troubled)
    times.times do
      db[StatusPage::STATES].update(checked_at: ago(60))
      round(**troubled)
    end
  end

  def round(**troubled)
    readings = StatusPage::COMPONENTS.to_h do |name|
      [name, StatusPage::Readings::Reading.new(level: troubled.fetch(name.to_sym, "OPERATIONAL"), causes: ["a \"cause\""])]
    end
    StatusPage::Record.new(db).call(readings)
  end

  def page = described_class.read(db)
  def part(name) = page[:components].find { it.name == name }
  def today(name) = part(name).days.last

  def announce(token: operator, id: SecureRandom.uuid, **changes)
    fields = { kind: "INCIDENT", title: "Late emails", level: "DEGRADED", components: %w[emails], body: "Working on it." }
    described_class.open(db, token:, id:, **fields, **changes)
  end

  it "opens an incident after two bad checks and closes it after five good ones" do
    checks(1, emails: "DEGRADED")
    expect(part("emails").level).to eq("OPERATIONAL")
    expect(page[:open]).to be_empty

    checks(1, emails: "DEGRADED")
    expect(part("emails").level).to eq("DEGRADED")
    expect(page[:open]).to contain_exactly(have_attributes(title: "Emails are late", stage: "INVESTIGATING",
                                                           components: %w[emails]))

    checks(4)
    expect(page[:open].size).to eq(1)
    checks(1)
    expect(page[:open]).to be_empty
    expect(page[:past].first).to have_attributes(title: "Emails are late", stage: "RESOLVED", resolved_at: be_a(Time))
    expect(page[:past].first.updates.map(&:stage)).to eq(%w[RESOLVED INVESTIGATING])
  end

  it "keeps one incident when trouble spreads or gets worse, and writes only then" do
    checks(6, emails: "DEGRADED")
    checks(3, emails: "DEGRADED", payments: "OUTAGE")
    expect(page[:open]).to contain_exactly(
      have_attributes(title: "Parts of jwallet are not available", level: "OUTAGE", components: %w[payments emails],
                      updates: have_attributes(size: 2))
    )
  end

  it "adds up measured time only" do
    checks(3, payouts: "DEGRADED")
    checks(2)
    expect(today("payouts")).to have_attributes(operational_secs: be_between(118, 124), degraded_secs: be_between(178, 186),
                                                outage_secs: 0)

    db[StatusPage::STATES].update(checked_at: ago(3600))
    round
    expect(today("payouts").operational_secs).to be < 130
  end

  it "leaves an incident to people once one of them has written" do
    checks(2, emails: "DEGRADED")
    incident = page[:open].first
    update = SecureRandom.uuid
    2.times do
      described_class.update(db, token: operator, id: update, incident_id: incident.id, stage: "IDENTIFIED", body: "Found it.")
    end
    checks(6)
    expect(page[:open]).to contain_exactly(have_attributes(id: incident.id, stage: "IDENTIFIED",
                                                           updates: have_attributes(size: 2)))
    expect(part("emails").level).to eq("DEGRADED")

    described_class.update(db, token: operator, id: SecureRandom.uuid, incident_id: incident.id, stage: "RESOLVED",
                               body: "Fixed.")
    expect(part("emails").level).to eq("OPERATIONAL")
    expect do
      described_class.update(db, token: operator, id: SecureRandom.uuid, incident_id: incident.id, stage: "MONITORING",
                                 body: "Hm")
    end
      .to raise_error(StatusPage::Closed)
  end

  it "does not open a second incident for what staff already announced" do
    announce
    checks(3, emails: "OUTAGE", payouts: "DEGRADED")
    expect(page[:open].map(&:components)).to contain_exactly(%w[emails], %w[payouts])
  end

  it "shows planned work before it starts, and as maintenance while it is on" do
    later = Time.now + 3600
    id = announce(kind: "MAINTENANCE", level: "OPERATIONAL", components: %w[payouts], starts_at: later, ends_at: later + 600)
    expect(page[:open].map(&:id)).to eq([id])
    expect(part("payouts").level).to eq("OPERATIONAL")

    db[StatusPage::INCIDENTS].where(id:).update(starts_at: ago(60))
    expect(part("payouts").level).to eq("MAINTENANCE")
    checks(2, payouts: "OUTAGE")
    expect(page[:open].size).to eq(1)

    db[StatusPage::INCIDENTS].where(id:).update(ends_at: ago(1))
    checks(1, payouts: "OUTAGE")
    expect(page[:past].find { it.id == id }).to have_attributes(stage: "COMPLETED", updates: have_attributes(size: 2))
    expect(page[:open]).to contain_exactly(have_attributes(title: "Payouts are not going out"))
  end

  it "takes the same request once, and records who wrote it" do
    id = SecureRandom.uuid
    2.times { announce(id:) }
    expect(described_class.find!(db, id).updates.size).to eq(1)
    events = db[Audit::EVENTS].where(target: "incident:#{id}")
    expect(events.select_map(:action)).to eq(["status.incident_opened"])
  end

  it "refuses people who may only look, and what makes no sense" do
    expect { announce(token: staff("VIEWER")) }.to raise_error(StatusPage::NotAllowed)
    expect { announce(token: "ops_no") }.to raise_error(Operators::Unauthenticated)
    expect { announce(components: %w[moon]) }.to raise_error(StatusPage::InvalidRequest)
    expect { announce(title: " ") }.to raise_error(StatusPage::InvalidRequest, /title/)
    expect { announce(kind: "MAINTENANCE") }.to raise_error(StatusPage::InvalidRequest, /starts and ends/)
    expect do
      described_class.update(db, token: operator, id: SecureRandom.uuid, incident_id: SecureRandom.uuid, stage: "RESOLVED",
                                 body: "x")
    end
      .to raise_error(StatusPage::NotFound)
  end

  describe StatusPage::Readings do
    def read(probes: {}, alerts: []) = described_class.new(db).call(probes:, alerts:)

    it "calls what is behind a closed door an outage" do
      found = read(probes: { "edge_api" => false, "web" => true })
      expect(found["payments"].level).to eq("OUTAGE")
      expect(found["developers"].causes).to include("edge_api does not answer")
      expect(found["payouts"].causes).not_to include("edge_api does not answer")
    end

    it "heeds alerts it knows, and says nothing about the books" do
      alerts = [{ name: "EmailBacklog" }, { name: "LedgerOutOfBalance", severity: "page" },
                { name: "ServiceDown", severity: "page", service: "webhook-delivery" },
                { name: "PaymentOutcomeUnknown", severity: "warn" }]
      found = read(alerts:)
      expect(found["emails"].causes).to include("alert EmailBacklog")
      expect(found["developers"].level).to eq("OUTAGE")
      expect(found.values.flat_map(&:causes).grep(/Ledger|Outcome/)).to be_empty
    end

    it "notices payments that are stuck" do
      ids = Array.new(3) { SecureRandom.uuid }
      wallet_id = new_wallet
      ids.each do |id|
        db[Sequel[:payments][:payment_attempts]].insert(
          id:, kind: "TOPUP", status: "UNKNOWN", wallet_id:, capture_method: "automatic", amount: 1_000, currency: "USD",
          stripe_payment_method_id: "pm_card_visa", updated_at: ago(1200)
        )
      end
      expect(read["topups"]).to have_attributes(level: "DEGRADED", causes: include(/top-ups without an answer/))
    ensure
      db[Sequel[:payments][:payment_attempts]].where(id: ids).update(status: "FAILED")
    end
  end
end
