# frozen_string_literal: true

require "jwallet/core/status_service"

RSpec.describe Jwallet::Core::StatusService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:staff) do
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role: "OPERATOR", actor: "spec")
                  .fetch("operator_id")
    v1::StaffContext.new(session_token: Operators.open_session(db, operator_id: id, via: "spec").fetch("token"))
  end

  def announce(**fields)
    request = { staff:, id: SecureRandom.uuid, kind: "INCIDENT", title: "Late payouts", level: "DEGRADED",
                components: %w[payouts], body: "Looking into it." }.merge(fields)
    service.open_incident(v1::OpenIncidentRequest.new(**request), nil)
  end

  def close(incident)
    request = v1::UpdateIncidentRequest.new(staff:, id: SecureRandom.uuid, incident_id: incident.id, stage: "RESOLVED",
                                            body: "Fixed.")
    service.update_incident(request, nil)
  end

  it "records a check and reports every part" do
    probe = v1::StatusProbe.new(name: "edge_api", ok: false)
    alert = v1::FiringAlert.new(name: "EmailBacklog", severity: "warn")
    answer = service.record_status_check(v1::RecordStatusCheckRequest.new(probes: [probe], alerts: [alert]), nil)
    expect(answer.troubled.to_a).to include("payments", "emails")

    page = service.get_status(v1::GetStatusRequest.new, nil)
    expect(page.components.map(&:name)).to eq(StatusPage::COMPONENTS)
    expect(page.checked_at_unix).to be_within(5).of(Time.now.to_i)
  end

  it "opens and closes an incident" do
    incident = announce
    expect(incident).to have_attributes(stage: "INVESTIGATING", automatic: false, components: %w[payouts], ends_at_unix: 0)
    expect(service.get_status(v1::GetStatusRequest.new(days: 1), nil).open.map(&:id)).to include(incident.id)
    expect(close(incident)).to have_attributes(stage: "RESOLVED", updates: have_attributes(size: 2))
    expect { close(incident) }.to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("incident_closed") }
  end

  it "answers refusals with codes" do
    expect { announce(staff: nil) }.to raise_error(GRPC::Unauthenticated)
    expect { announce(title: "") }.to raise_error(GRPC::InvalidArgument)
  end
end
