# frozen_string_literal: true

require "jwallet/core/personal_data_service"

RSpec.describe Jwallet::Core::PersonalDataService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:email) { "ana-#{SecureRandom.hex(5)}@example.com" }
  let(:buyer_id) do
    started = BuyerAccounts.start_sign_in(db, email:)
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]).dig("account", "buyer_id")
  end

  around do |example|
    ENV["JWALLET_SHOW_SIGN_IN_CODES"] = "1"
    example.run
  ensure
    ENV.delete("JWALLET_SHOW_SIGN_IN_CODES")
  end

  def confirmed(action)
    started = service.start_personal_data_action(v1::StartPersonalDataActionRequest.new(buyer_id:, action:), nil)
    v1::ConfirmPersonalDataActionRequest.new(buyer_id:, confirmation_id: started.confirmation_id, code: started.code)
  end

  def staff(role)
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role:, actor: "spec")["operator_id"]
    v1::StaffContext.new(session_token: Operators.open_session(db, operator_id: id, via: "spec").fetch("token"))
  end

  it "downloads, deletes and tells Stripe's part of it" do
    file = service.download_personal_data(confirmed("download"), nil).file
    expect(JSON.parse(Zlib.gunzip(file)).dig("account", "email")).to eq(email)

    db[BuyerAccounts::ACCOUNTS].where(buyer_id:).update(stripe_customer_id: customer = "cus_#{SecureRandom.hex(8)}")
    expect(service.schedule_account_deletion(confirmed("delete"), nil).delete_at_unix).to be > Time.now.to_i
    db[PersonalData::DELETIONS].where(buyer_id:).update(due_at: Time.now - 60)
    swept = service.sweep_personal_data(v1::SweepPersonalDataRequest.new, nil)
    expect(swept.failed).to eq(0)
    mine = swept.customers.find { it.stripe_customer_id == customer }
    service.record_deleted_at_stripe(v1::RecordDeletedAtStripeRequest.new(deletion_id: mine.deletion_id), nil)
    expect(service.sweep_personal_data(v1::SweepPersonalDataRequest.new, nil).customers).not_to include(mine)

    look = v1::LookUpDeletedAccountRequest.new(staff: staff("ADMIN"), buyer_id:, reason: "Court order")
    expect(service.look_up_deleted_account(look, nil).email).to eq(email)
    expect(service.get_data_cleanup(v1::GetDataCleanupRequest.new(staff: look.staff),
                                    nil)).to have_attributes(deleted: be_positive, may_look_up: true)
  end

  it "answers refusals with codes" do
    new_wallet(balance: 100, owner_id: buyer_id)
    expect { confirmed("delete") }.to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["blockers"]).to eq("money_left") }
    wrong = confirmed("download").tap { |request| request.code = request.code == "000000" ? "111111" : "000000" }
    expect { service.download_personal_data(wrong, nil) }.to raise_error(GRPC::Unauthenticated) { expect(it.metadata["error-code"]).to eq("code_invalid") }
    expect { service.get_personal_data(v1::GetPersonalDataRequest.new(buyer_id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    expect { service.get_data_cleanup(v1::GetDataCleanupRequest.new, nil) }.to raise_error(GRPC::Unauthenticated)
    look = v1::LookUpDeletedAccountRequest.new(staff: staff("VIEWER"), buyer_id:, reason: "Curious")
    expect { service.look_up_deleted_account(look, nil) }.to raise_error(GRPC::PermissionDenied)
  end
end
