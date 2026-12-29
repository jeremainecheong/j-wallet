# frozen_string_literal: true

RSpec.describe HelpDesk, :db do
  let(:operator) { staff("OPERATOR") }
  let(:viewer) { staff("VIEWER") }
  let(:email) { "ines-#{SecureRandom.hex(6)}@example.com" }
  let(:id) { SecureRandom.uuid }

  def staff(role)
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role:, actor: "spec")["operator_id"]
    Operators.open_session(db, operator_id: id, via: "spec").fetch("token")
  end

  def ask(id: SecureRandom.uuid, **changes)
    question = { email:, topic: "payment", body: "Where is my refund?", name: "Ines Calder" }
    described_class.ask(db, id:, **question, **changes)
  end

  def mail(template) = db[Jwallet::Mailer::Queue::TABLE].where(template:, recipient: email).reverse(:created_at).first

  # What the queue holds for the sender alone.
  def secrets(template)
    row = mail(template)
    Jwallet::Mailer::Vault.open(row[:secrets].to_s, context: row[:dedupe_key])
  end

  def link = secrets("help_received").fetch("token")

  def answer(token: operator, body: "It left this morning.", **)
    described_class.answer(db, token:, request_id: id, id: SecureRandom.uuid, body:, **)
  end

  def waiting = described_class.list(db, token: operator).first.map(&:id)

  it "takes a question once and mails a link without repeating what was asked" do
    reference = ask(id:)
    expect(reference).to match(/\AH-[2-9A-Y]{6}\z/)
    expect(ask(id:)).to eq(reference)
    expect(mail("help_received")[:data].to_s).not_to include("refund", "Ines")
    expect(described_class.open_link(db, secret: link)).to have_attributes(reference:, state: "OPEN", email: "", name: "")
  end

  it "keeps what people write and who they are encrypted" do
    ask(id:)
    stored = db[described_class::REQUESTS].where(id:).first.slice(:name, :secret).values +
             db[described_class::MESSAGES].where(request_id: id).select_map(:body)
    expect(stored).to all(start_with("enc1."))
  end

  it "carries a conversation back and forth" do
    ask(id:)
    expect(answer).to have_attributes(state: "ANSWERED", confirmed: false)
    expect(secrets("help_reply")).to include("answer" => "It left this morning.", "token" => link)

    seen = described_class.reply(db, secret: link, id: SecureRandom.uuid, body: "Thank you")
    expect(seen.messages.map { [it.author, it.body, it.staff_name] })
      .to eq([["CUSTOMER", "Where is my refund?", ""], ["STAFF", "It left this morning.", ""], ["CUSTOMER", "Thank you", ""]])
    expect(described_class.find(db, token: operator, id:)).to have_attributes(state: "OPEN", confirmed: true, name: "Ines Calder")
  end

  it "keeps notes between staff" do
    ask(id:)
    noted = answer(body: "Refund re_1 looks stuck", internal: true)
    expect(noted.state).to eq("OPEN")
    expect(noted.messages.last).to have_attributes(internal: true, staff_name: "Nadia")
    expect(mail("help_reply")).to be_nil
    expect(described_class.open_link(db, secret: link).messages.size).to eq(1)
  end

  it "sends the same answer once" do
    ask(id:)
    once = { id: SecureRandom.uuid, token: operator, request_id: id, body: "Done" }
    2.times { described_class.answer(db, **once) }
    expect(db[Jwallet::Mailer::Queue::TABLE].where(template: "help_reply", recipient: email).count).to eq(1)
  end

  it "closes, and opens again when they write back" do
    ask(id:)
    expect(described_class.close(db, token: operator, id:).state).to eq("CLOSED")
    expect(waiting).not_to include(id)
    described_class.reply(db, secret: link, id: SecureRandom.uuid, body: "Still not here")
    expect(described_class.find(db, token: operator, id:).state).to eq("OPEN")
  end

  it "puts whoever has waited longest first, page by page" do
    db[described_class::REQUESTS].update(state: "CLOSED")
    stub_const("HelpDesk::PAGE", 2)
    ids = Array.new(3) { SecureRandom.uuid }
    ids.each_with_index do |one, i|
      ask(id: one)
      db[described_class::REQUESTS].where(id: one).update(state_since: Sequel.lit("now() - ?::INTERVAL", "#{9 - i} minutes"))
    end
    first, cursor, open_count = described_class.list(db, token: operator)
    second, over, = described_class.list(db, token: operator, cursor:)
    expect([first.map(&:id) + second.map(&:id), over, open_count]).to eq([ids, nil, 3])
  end

  it "lets a role that only looks read, with the person's details shortened" do
    ask(id:)
    expect(described_class.find(db, token: viewer, id:)).to have_attributes(name: "I. C.", email: "i***@example.com")
    expect { answer(token: viewer) }.to raise_error(described_class::NotAllowed)
    expect { described_class.close(db, token: viewer, id:) }.to raise_error(described_class::NotAllowed)
    actions = db[Audit::EVENTS].where(target: "help:#{id}").order(:occurred_at).select_map(:action)
    expect(actions).to eq(%w[help.opened help.change_refused help.change_refused])
  end

  it "shows staff which customers have that address" do
    buyer_id = SecureRandom.uuid
    db[Sequel[:identity][:buyer_accounts]].insert(buyer_id:, email:)
    ask(id:)
    owners = described_class.find(db, token: operator, id:).customers
    expect(owners.map { it.ref.to_s }).to eq(["buyer:#{buyer_id}"])
  end

  it "limits how often one address is mailed" do
    described_class::HOURLY.times { ask }
    expect { ask }.to raise_error(described_class::TooMany)
  end

  it "refuses what it cannot use" do
    [{ email: "nope" }, { topic: "gossip" }, { body: " " }, { body: "x" * 4_001 }, { id: "7" }].each do |wrong|
      expect { ask(**wrong) }.to raise_error(described_class::InvalidRequest)
    end
    expect { described_class.open_link(db, secret: "guess") }.to raise_error(described_class::NotFound)
    expect { described_class.find(db, token: operator, id: "x") }.to raise_error(described_class::NotFound)
    expect { described_class.list(db, token: "nobody") }.to raise_error(Operators::Unauthenticated)
  end
end
