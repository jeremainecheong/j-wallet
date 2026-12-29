# frozen_string_literal: true

RSpec.describe PersonalData, :db do
  let(:email) { "ines-#{SecureRandom.hex(6)}@example.com" }
  let(:buyer_id) { open_account(email) }

  def open_account(email)
    started = BuyerAccounts.start_sign_in(db, email:)
    BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]).dig("account", "buyer_id")
  end

  def confirm(action, id = buyer_id)
    started = described_class.start_confirmation(db, buyer_id: id, action:)
    { buyer_id: id, confirmation_id: started["sign_in_id"], code: started["code"] }
  end

  def copy = JSON.parse(Zlib.gunzip(described_class.download(db, **confirm("download"))))
  def schedule = described_class.schedule_deletion(db, **confirm("delete"))
  def deletion = db[described_class::DELETIONS].where(buyer_id:).reverse(:requested_at).first
  def account = db[BuyerAccounts::ACCOUNTS].where(buyer_id:).first
  def mails(template) = db[Jwallet::Mailer::Queue::TABLE].where(template:, owner: "buyer:#{buyer_id}").count

  def staff(role)
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia", role:, actor: "spec")["operator_id"]
    Operators.open_session(db, operator_id: id, via: "spec").fetch("token")
  end

  # Moves the deletion's date to now and runs it.
  def let_time_pass
    db[described_class::DELETIONS].where(buyer_id:).update(due_at: Sequel.lit("now() - INTERVAL '1 minute'"))
    described_class::Schedule.new(db).run_due
  end

  def submit_name
    Identity.submit_profile(db, actor: "spec", key: SecureRandom.uuid, buyer_id:, first_name: "Ines", last_name: "Calder",
                                country: "US")
  end

  describe "downloading" do
    it "holds the person, their money and what they did" do
      submit_name
      wallet = new_wallet(balance: 50_00, owner_id: buyer_id)
      friend = new_wallet(owner_id: open_account("ben-#{email}"))
      Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet, to_wallet_id: friend, amount: usd(12_50))

      expect(copy).to include(
        "account" => include("email" => email, "first_name" => "Ines", "last_name" => "Calder"),
        "balances" => [{ "amount" => "37.50", "currency" => "USD" }],
        "transfers" => [include("direction" => "sent", "amount" => "12.50", "other_person" => "ben-#{email}")],
        "emails_we_sent" => include(include("kind" => "welcome"))
      )
    end

    it "includes conversations with support, without the notes between staff" do
      HelpDesk.ask(db, id: SecureRandom.uuid, email:, topic: "privacy", body: "What do you know about me?")
      request = db[Sequel[:help_desk][:requests]].where(email:)
      request.update(confirmed_at: Sequel::CURRENT_TIMESTAMP)
      HelpDesk.answer(db, token: staff("OPERATOR"), request_id: request.get(:id), id: SecureRandom.uuid, body: "Careful",
                          internal: true)
      expect(copy.dig("messages_with_support", 0, "messages").map { it["text"] }).to eq(["What do you know about me?"])
    end

    it "needs the code mailed for a download" do
      deletion = confirm("delete")
      expect { described_class.download(db, **deletion) }.to raise_error(BuyerAccounts::CodeExpired)
      stranger = confirm("download", open_account("eve-#{email}"))
      expect { described_class.download(db, **stranger, buyer_id:) }.to raise_error(BuyerAccounts::CodeExpired)
    end

    it "cannot be signed in with its code" do
      started = described_class.start_confirmation(db, buyer_id:, action: "download")
      expect { BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]) }
        .to raise_error(BuyerAccounts::CodeExpired)
    end
  end

  describe "deleting" do
    it "waits two weeks, in which the buyer can take it back" do
      expect(schedule.delete_at).to be_within(3600).of(Time.now + (14 * 86_400))
      expect(described_class.cancel_deletion(db, buyer_id:).delete_at).to be_nil
      let_time_pass
      expect([deletion[:status], account[:email], mails("deletion_cancelled")]).to eq(["CANCELLED", email, 1])
    end

    it "does not start while there is money in the wallet" do
      new_wallet(balance: 100, owner_id: buyer_id)
      expect { confirm("delete") }.to raise_error(described_class::NotYet) { expect(it.blockers).to eq(["money_left"]) }
    end

    it "is held, and says so once, when something came up in between" do
      schedule
      Identity.restrict(db, actor: "spec", key: SecureRandom.uuid, buyer_id:, product: "send_money", reason: "account_review")
      2.times { let_time_pass }
      expect([deletion[:status], deletion[:held_by], mails("deletion_held")]).to eq(["SCHEDULED", "account_stopped", 1])
    end

    it "removes the person and frees their address" do
      submit_name
      HelpDesk.ask(db, id: SecureRandom.uuid, email:, topic: "other", body: "Hello")
      db[BuyerAccounts::ACCOUNTS].where(buyer_id:).update(stripe_customer_id: customer = "cus_#{SecureRandom.hex(8)}")
      schedule
      let_time_pass

      expect(account).to include(email: "#{buyer_id}@deleted.invalid", stripe_customer_id: nil, deleted_at: be_a(Time))
      expect(deletion).to include(status: "DONE", stripe_customer_id: customer)
      left = { identity: :buyer_profiles, integration: :emails, help_desk: :requests }.sum do |schema, table|
        key = { buyer_profiles: { buyer_id: }, emails: { recipient: email }, requests: { email: } }.fetch(table)
        db[Sequel[schema][table]].where(key).count
      end
      expect(left).to eq(0)
      expect(open_account(email)).not_to eq(buyer_id)
    end

    it "keeps payments, and who made them for an administrator with a reason" do
      submit_name
      wallet = new_wallet(balance: 20_00, owner_id: buyer_id)
      order = new_order(new_merchant, 20_00)
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order, wallet_id: wallet)
      schedule
      let_time_pass
      expect(db[Sequel[:payments][:payments]].where(order_id: order).count).to eq(1)

      look = { buyer_id:, reason: "Court order 1234" }
      expect(described_class.kept_identity(db, token: staff("ADMIN"),
                                               **look)).to include("email" => email, "first_name" => "Ines")
      expect(db[Audit::EVENTS].where(action: "personal_data.identity_looked_up", target: "buyer:#{buyer_id}").count).to eq(1)
      expect { described_class.kept_identity(db, token: staff("OPERATOR"), **look) }.to raise_error(described_class::NotAllowed)
    end

    it "never mails a deleted account" do
      schedule
      let_time_pass
      Jwallet::Shared::Db.transaction(db) { BuyerAccounts.notify(db, account, "signed_out_everywhere", SecureRandom.uuid) }
      expect(db[Jwallet::Mailer::Queue::TABLE].where(recipient: account[:email]).count).to eq(0)
    end
  end

  it "shows staff what the clean-up did" do
    db[described_class::CLEANUPS].delete
    described_class::Cleanup.new(db).call
    rules = described_class.overview(db, token: staff("VIEWER")).rules
    expect(rules.map(&:key)).to eq(described_class::Cleanup::TARGETS.keys)
    expect(rules.map(&:ran_at)).to all(be_within(60).of(Time.now))
  end
end
