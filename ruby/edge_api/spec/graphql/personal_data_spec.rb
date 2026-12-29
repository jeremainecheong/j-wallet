# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe PersonalData do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:delete_at) { Time.utc(2027, 1, 12, 8) }
  let(:going) { v1::PersonalDataStanding.new(delete_at_unix: delete_at.to_i, blockers: ["money_left"]) }

  before { Rails.cache.clear }

  def mutate(name, input, fields = "errors { code }", **)
    query = "mutation($input: #{name.upcase_first}Input!) { #{name}(input: $input) { #{fields} } }"
    run_graphql(query, variables: { "input" => input }, **).dig("data", name)
  end

  def code_refused(reason) = GRPC::Unauthenticated.new("That code is not right", { "error-code" => reason })

  it "says when the account goes and what stands in the way" do
    allow(personal_data_stub).to receive(:get_personal_data).and_return(going)
    found = run_graphql("{ viewer { personalData { deleteAt blockers } } }").dig("data", "viewer", "personalData")
    expect(found).to eq("deleteAt" => "2027-01-12T08:00:00Z", "blockers" => ["money_left"])
  end

  it "has nothing to say to sandbox guests" do
    allow(personal_data_stub).to receive(:get_personal_data).and_raise(GRPC::NotFound)
    expect(run_graphql("{ viewer { personalData { deleteAt } } }")).to eq("data" => { "viewer" => { "personalData" => nil } })
  end

  it "mails a code and shows it only in the sandbox" do
    allow(personal_data_stub).to receive(:start_personal_data_action)
      .with(v1::StartPersonalDataActionRequest.new(buyer_id: BuyerGraphqlHelpers::BUYER_ID, action: "download"), anything)
      .and_return(v1::StartPersonalDataActionResponse.new(confirmation_id: "c1", code: "123456"))
    start = -> { mutate("startPersonalDataAction", { action: "DOWNLOAD" }, "confirmationId devCode", **it) }
    expect(start.call({})).to eq("confirmationId" => "c1", "devCode" => nil)
    expect(start.call({ show_sign_in_codes: true })).to include("devCode" => "123456")
  end

  it "hands over the file, or says that the code is wrong" do
    confirm = { confirmationId: "c1", code: "123 456" }
    request = v1::ConfirmPersonalDataActionRequest.new(buyer_id: BuyerGraphqlHelpers::BUYER_ID, confirmation_id: "c1",
                                                       code: "123456")
    file = v1::DownloadPersonalDataResponse.new(file: Zlib.gzip('{"name":"Zoë"}'))
    allow(personal_data_stub).to receive(:download_personal_data).with(request, anything).and_return(file)
    expect(mutate("downloadPersonalData", confirm, "file")).to eq("file" => '{"name":"Zoë"}')

    allow(personal_data_stub).to receive(:download_personal_data).and_raise(code_refused("code_expired"))
    expect(mutate("downloadPersonalData", confirm)).to eq("errors" => [{ "code" => "CODE_EXPIRED" }])
  end

  it "schedules a deletion and takes it back" do
    allow(personal_data_stub).to receive_messages(schedule_account_deletion: going,
                                                  cancel_account_deletion: v1::PersonalDataStanding.new)
    fields = "personalData { deleteAt } errors { code }"
    expect(mutate("scheduleAccountDeletion", { confirmationId: "c1", code: "123456" }, fields))
      .to eq("personalData" => { "deleteAt" => "2027-01-12T08:00:00Z" }, "errors" => [])
    expect(mutate("cancelAccountDeletion", {}, fields)).to eq("personalData" => { "deleteAt" => nil }, "errors" => [])
  end

  it "refuses to start a deletion while money is open" do
    allow(personal_data_stub).to receive(:start_personal_data_action).and_raise(refused("not_deletable", "not yet"))
    expect(mutate("startPersonalDataAction", { action: "DELETE" })).to eq("errors" => [{ "code" => "NOT_DELETABLE" }])
  end

  it "needs a signed-in buyer" do
    answer = run_graphql("mutation { cancelAccountDeletion(input: {}) { errors { code } } }", buyer_id: nil)
    expect(answer.dig("errors", 0, "extensions", "code")).to eq("UNAUTHENTICATED")
  end
end
