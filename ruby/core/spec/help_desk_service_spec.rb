# frozen_string_literal: true

require "jwallet/core/help_desk_service"

RSpec.describe Jwallet::Core::HelpDeskService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:id) { SecureRandom.uuid }
  let(:question) do
    v1::AskForHelpRequest.new(id:, email: "ana-#{SecureRandom.hex(5)}@example.com", topic: "wallet", body: "Hello")
  end

  def staff(role = "OPERATOR")
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role:, actor: "spec")["operator_id"]
    v1::StaffContext.new(session_token: Operators.open_session(db, operator_id: id, via: "spec").fetch("token"))
  end

  def secret
    row = db[Jwallet::Mailer::Queue::TABLE].where(dedupe_key: "help_received/#{id}").first
    Jwallet::Mailer::Vault.open(row[:secrets].to_s, context: row[:dedupe_key]).fetch("token")
  end

  it "takes a question, an answer and a reply" do
    reference = service.ask_for_help(question, nil).reference
    operator = staff
    listed = service.list_help_requests(v1::ListHelpRequestsRequest.new(staff: operator, state: "OPEN"), nil)
    expect(listed.open_count).to be_positive

    answer = v1::AnswerHelpRequestRequest.new(staff: operator, request_id: id, id: SecureRandom.uuid, body: "Hi")
    answered = service.answer_help_request(answer, nil)
    expect(answered).to have_attributes(reference:, state: "ANSWERED", email: question.email)
    replied = service.reply_by_link(v1::ReplyByLinkRequest.new(secret:, id: SecureRandom.uuid, body: "Thanks"), nil)
    expect(replied).to have_attributes(state: "OPEN", email: "", messages: have_attributes(size: 3))
    close = v1::CloseHelpRequestRequest.new(staff: operator, request_id: id)
    expect(service.close_help_request(close, nil).state).to eq("CLOSED")
  end

  it "answers refusals with codes" do
    service.ask_for_help(question, nil)
    viewer = staff("VIEWER")
    expect { service.close_help_request(v1::CloseHelpRequestRequest.new(staff: viewer, request_id: id), nil) }.to raise_error(GRPC::PermissionDenied)
    expect { service.get_help_request(v1::GetHelpRequestRequest.new(request_id: id), nil) }.to raise_error(GRPC::Unauthenticated)
    expect { service.open_help_link(v1::OpenHelpLinkRequest.new(secret: "x"), nil) }.to raise_error(GRPC::NotFound)
    expect { service.ask_for_help(v1::AskForHelpRequest.new, nil) }.to raise_error(GRPC::InvalidArgument)
    HelpDesk::HOURLY.pred.times { service.ask_for_help(question.dup.tap { |q| q.id = SecureRandom.uuid }, nil) }
    question.id = SecureRandom.uuid
    expect { service.ask_for_help(question, nil) }.to raise_error(GRPC::ResourceExhausted)
  end
end
