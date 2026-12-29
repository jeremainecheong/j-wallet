# frozen_string_literal: true

require_relative "support"

RSpec.describe Accounts::SignIn, :db do
  let(:email) { new_email }

  def start = described_class.start(db, email:)
  def verify(started, code: started["code"]) = described_class.verify(db, sign_in_id: started["sign_in_id"], code:)
  def wrong(code) = format("%06d", (code.to_i + 1) % 1_000_000)

  it "creates the user on first sign-in and finds them after that" do
    first = verify(described_class.start(db, email: "  #{email.upcase} "))
    second = verify(start)
    expect(first).to include("created" => true, "token" => start_with("ses_"))
    expect(second).to include("created" => false)
    expect(second["user"]).to include("id" => first["user"]["id"], "email" => email)
  end

  it "emails the code, encrypted while it waits" do
    started = start
    mail = db[Jwallet::Mailer::Queue::TABLE].where(dedupe_key: "team_sign_in_code/#{started['sign_in_id']}").first
    expect(mail).to include(recipient: email, template: "team_sign_in_code")
    expect(mail.values.join(" ")).not_to include(started["code"])
  end

  it "stores neither the code nor the session token" do
    started = start
    token = verify(started)["token"]
    stored = db[described_class::CODES].where(email:).first.values + db[Accounts::Sessions::TABLE].order(:created_at).last.values
    expect(stored.map(&:to_s)).not_to include(started["code"], token)
  end

  it "accepts a code once" do
    started = start
    verify(started)
    expect { verify(started) }.to raise_error(described_class::CodeExpired)
  end

  it "allows five guesses, counted even though each call fails" do
    started = start
    4.times { expect { verify(started, code: wrong(started["code"])) }.to raise_error(described_class::CodeInvalid) }
    expect { verify(started, code: wrong(started["code"])) }.to raise_error(described_class::CodeExpired)
    expect { verify(started) }.to raise_error(described_class::CodeExpired)
  end

  it "limits codes per address" do
    5.times { start }
    expect { start }.to raise_error(Accounts::RateLimited)
  end

  it "refuses things that are not addresses" do
    ["", "nobody", "a@b", "a b@example.com", "#{'x' * 250}@example.com"].each do |bad|
      expect { described_class.start(db, email: bad) }.to raise_error(Accounts::InvalidRequest)
    end
  end
end
