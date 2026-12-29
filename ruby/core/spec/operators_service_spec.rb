# frozen_string_literal: true

require "uri"
require "jwallet/core/operators_service"

RSpec.describe Jwallet::Core::OperatorsService, :db do
  let(:service) { described_class.new(db:) }
  let(:email) { "ops-#{SecureRandom.hex(6)}@example.com" }
  let!(:created) { Operators.create(db, email:, name: "Spec Operator", role: "VIEWER", actor: "spec") }
  let(:operator_id) { created.fetch("operator_id") }
  let(:now_step) { Time.now.to_i / Operators::Totp::STEP }

  around do |example|
    Jwallet::Shared::FieldCipher.default = Jwallet::Shared::FieldCipher.new("spec:#{'0f' * 32}")
    example.run
    Jwallet::Shared::FieldCipher.default = nil
  end

  def code(step = now_step)
    encoded = URI.decode_www_form(URI(created.fetch("totp_uri")).query).to_h.fetch("secret")
    bits = encoded.chars.map { |c| format("%05b", Operators::Totp::ALPHABET.index(c)) }.join
    Operators::Totp.code([bits[0, 160]].pack("B*"), step)
  end

  def sign_in(password: created.fetch("password"), code: self.code, email: self.email)
    service.sign_in_operator(Jwallet::Core::V1::SignInOperatorRequest.new(email:, password:, code:, ip: "203.0.113.9"), nil)
  end

  def authenticate(token, **)
    service.authenticate_operator(Jwallet::Core::V1::AuthenticateOperatorRequest.new(token:, **), nil).operator
  end

  def audit(**where) = db[Audit::EVENTS].where(**where).order(:occurred_at).select_map(:action)

  it "signs in with the password and an authenticator code, and ends the session on sign-out" do
    session = sign_in(email: " #{email.upcase} ")
    expect(session.operator).to have_attributes(operator_id:, email:, role: "VIEWER")
    expect(session.expires_at_unix).to be_within(60).of(Time.now.to_i + Operators::SESSION_SECONDS)
    expect(authenticate(session.token).operator_id).to eq(operator_id)

    2.times { service.sign_out_operator(Jwallet::Core::V1::SignOutOperatorRequest.new(token: session.token), nil) }
    expect { authenticate(session.token) }.to raise_error(GRPC::Unauthenticated, /sign in/)
    expect(audit(actor_id: operator_id)).to eq(%w[operator.signed_in operator.signed_out])
  end

  it "answers the same for a wrong password, a wrong code and an unknown email" do
    right = code
    wrong = right == "000000" ? "000001" : "000000"
    attempts = [{ password: "nope" }, { code: wrong }, { code: "" }, { email: "nobody-#{email}" }]
    errors = attempts.map do |bad|
      sign_in(**bad)
    rescue GRPC::Unauthenticated => e
      [e.details, e.metadata["error-code"]]
    end
    expect(errors.uniq).to eq([["email, password or code is not right", "sign_in_refused"]])
    expect(audit(target: "operator:#{operator_id}")).to eq(%w[operator.created] + (%w[operator.sign_in_refused] * 3))
  end

  it "accepts each authenticator code once" do
    sign_in
    expect { sign_in }.to raise_error(GRPC::Unauthenticated)
  end

  it "locks after repeated failures, even for the right password, then lets the operator back in" do
    Operators::MAX_FAILURES.times { expect { sign_in(password: "guess") }.to raise_error(GRPC::Unauthenticated) }
    expect { sign_in }.to raise_error(GRPC::Unauthenticated)
    later = Time.now + Operators::LOCK_SECONDS + 1
    later_code = code(later.to_i / Operators::Totp::STEP)
    session = Operators.sign_in(db, email:, password: created.fetch("password"), code: later_code, now: later)
    expect(session.fetch("token")).to start_with("ops_")
  end

  it "counts every one of many simultaneous guesses" do
    race(12) { sign_in(password: "guess") }
    row = db[Operators::TABLE].where(id: operator_id).first
    expect(row[:locked_until]).to be > Time.now
    expect { sign_in }.to raise_error(GRPC::Unauthenticated)
  end

  it "ends sessions that sit idle, expire, or belong to a disabled operator" do
    idle, expired, disabled = Array.new(3) { Operators.open_session(db, operator_id:, via: "spec").fetch("token") }
    row = ->(token) { db[Operators::SESSIONS].where(token_hash: Sequel.blob(Digest::SHA256.digest(token))) }
    row.call(idle).update(last_seen_at: Time.now - Operators::IDLE_SECONDS - 5)
    row.call(expired).update(expires_at: Time.now - 1)
    [idle, expired].each { |token| expect { authenticate(token) }.to raise_error(GRPC::Unauthenticated) }

    expect(authenticate(disabled).operator_id).to eq(operator_id)
    Operators.disable(db, email:, actor: "spec")
    expect { authenticate(disabled) }.to raise_error(GRPC::Unauthenticated)
    expect { Operators.open_session(db, operator_id:, via: "spec") }.to raise_error(Operators::NotFound)
  end

  it "replaces credentials and ends old sessions on reset" do
    token = Operators.open_session(db, operator_id:, via: "spec").fetch("token")
    fresh = Operators.reset_credentials(db, email:, actor: "spec")
    expect(fresh.fetch("password")).not_to eq(created.fetch("password"))
    expect { authenticate(token) }.to raise_error(GRPC::Unauthenticated)
    expect { sign_in }.to raise_error(GRPC::Unauthenticated)
  end

  it "records what an operator looked at" do
    token = Operators.open_session(db, operator_id:, via: "spec").fetch("token")
    authenticate(token, operation: "LedgerLookup", target: "dispute:42", ip: "203.0.113.9")
    event = db[Audit::EVENTS].where(actor_id: operator_id, action: "console.viewed").first
    expect(event).to include(target: "dispute:42", ip: "203.0.113.9")
    expect(event[:details].to_s).to include("LedgerLookup")
  end

  it "keeps passwords, tokens and authenticator secrets out of the database" do
    session = sign_in
    stored = db[Operators::TABLE].where(id: operator_id).first
    expect(stored[:totp_secret]).to start_with("enc1.")
    expect(stored.values.map(&:to_s)).not_to include(created.fetch("password"))
    dump = [Operators::SESSIONS, Audit::EVENTS].flat_map { |t| db[t].reverse(t == Audit::EVENTS ? :occurred_at : :created_at).limit(20).all }
    expect(dump.to_s).not_to include(session.token)
  end

  it "gives no service role a way to change the audit log" do
    events = db[Audit::EVENTS].where(actor_id: operator_id)
    expect { events.delete }.to raise_error(Sequel::DatabaseError, /privilege/)
    expect { events.update(action: "x.y") }.to raise_error(Sequel::DatabaseError, /privilege/)
  end
end
