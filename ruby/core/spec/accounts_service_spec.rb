# frozen_string_literal: true

require "jwallet/core/accounts_service"

RSpec.describe Jwallet::Core::AccountsService, :db do
  def v1 = Jwallet::Core::V1

  subject(:accounts) { described_class.new(db:) }

  def sign_in(email = "svc-#{SecureRandom.hex(6)}@example.com")
    started = accounts.start_team_sign_in(v1::StartSignInRequest.new(email:), nil)
    accounts.verify_team_sign_in(
      v1::VerifyTeamSignInRequest.new(sign_in_id: started.sign_in_id, code: started.code, user_agent: "Safari"), nil
    )
  end

  def refusal
    yield
    nil
  rescue GRPC::BadStatus => e
    [e.class, e.metadata["error-code"]]
  end

  let(:owner) { sign_in }
  let(:organisation) do
    accounts.create_organisation(
      v1::CreateOrganisationRequest.new(user_id: owner.user.id, idempotency_key: "k", name: "Bakery"), nil
    )
  end
  let(:actor) { v1::OrganisationActor.new(user_id: owner.user.id, organisation_id: organisation.id) }
  let(:scope) { v1::ApiKeyScope.new(actor:, merchant_id: organisation.test_merchant_id) }

  it "signs a user in, says what they may do, and signs them out" do
    request = v1::AuthenticateSessionRequest.new(token: owner.token, merchant_id: organisation.test_merchant_id)
    expect(accounts.authenticate_session(request, nil).access)
      .to have_attributes(role: "OWNER", mode: "TEST", permissions: include("billing.manage"))
    expect(accounts.list_sessions(v1::UserRef.new(user_id: owner.user.id), nil).sessions.first.user_agent).to eq("Safari")

    accounts.revoke_session(v1::RevokeSessionRequest.new(user_id: owner.user.id), nil)
    expect(refusal { accounts.authenticate_session(request, nil) }).to eq([GRPC::Unauthenticated, "session_invalid"])
  end

  it "creates, rolls and revokes keys" do
    key = accounts.create_team_api_key(v1::CreateTeamApiKeyRequest.new(scope:, name: "Server"), nil)
    roll = v1::RollTeamApiKeyRequest.new(scope:, api_key_id: key.api_key_id, grace_seconds: 3600)
    rolled = accounts.roll_team_api_key(roll, nil)
    keys = accounts.list_team_api_keys(scope, nil).api_keys
    expect(keys.to_h { [it.id, it.expires_at_unix.positive?] }).to eq(key.api_key_id => true, rolled.api_key_id => false)
    revoked = accounts.revoke_team_api_key(v1::RevokeTeamApiKeyRequest.new(scope:, api_key_id: rolled.api_key_id), nil)
    expect(revoked.secret_sha256).to eq(Digest::SHA256.hexdigest(rolled.secret))
  end

  it "brings a second member in and out, and remembers it" do
    email = "guest-#{SecureRandom.hex(6)}@example.com"
    invited = accounts.create_invite(v1::CreateInviteRequest.new(actor:, email:, role: "SUPPORT"), nil)
    preview = accounts.preview_invite(v1::PreviewInviteRequest.new(token: invited.token), nil)
    expect(preview).to have_attributes(organisation_name: "Bakery", inviter: owner.user.email, role: "SUPPORT")
    guest = sign_in(email).user.id
    expect(accounts.get_profile(v1::UserRef.new(user_id: guest), nil).invites.map(&:id)).to eq([preview.id])
    accounts.accept_invite(v1::AcceptInviteRequest.new(user_id: guest, invite_id: preview.id), nil)
    expect(accounts.get_team(actor, nil).members.map(&:role)).to eq(%w[OWNER SUPPORT])

    accounts.remove_member(v1::RemoveMemberRequest.new(actor:, member_id: guest), nil)
    actions = accounts.list_audit_events(v1::ListAuditEventsRequest.new(actor:), nil).events.map(&:action)
    expect(actions).to eq(%w[member.removed member.joined member.invited organisation.created])
  end

  it "maps refusals to statuses and codes" do
    user_id = sign_in.user.id
    actor = v1::OrganisationActor.new(user_id:, organisation_id: SecureRandom.uuid)
    expect(refusal { accounts.get_team(actor, nil) }).to eq([GRPC::NotFound, "resource_missing"])
    expect(refusal { accounts.start_team_sign_in(v1::StartSignInRequest.new(email: "x"), nil) })
      .to eq([GRPC::InvalidArgument, "parameter_invalid"])
    expect(refusal { accounts.preview_invite(v1::PreviewInviteRequest.new(token: "inv_x"), nil) })
      .to eq([GRPC::NotFound, "invite_invalid"])
    expect(refusal { accounts.change_member_role(v1::ChangeMemberRoleRequest.new, nil) })
      .to eq([GRPC::InvalidArgument, "parameter_invalid"])
  end
end
