# frozen_string_literal: true

require "jwallet/core/support_service"

RSpec.describe Jwallet::Core::SupportService, :db do
  let(:v1) { Jwallet::Core::V1 }
  let(:service) { described_class.new(db:) }
  let(:tag) { SecureRandom.alphanumeric(8).downcase.tr("0-9", "a-j") }
  let(:email) { "#{tag}@example.com" }
  let(:operator) { staff("OPERATOR") }
  let(:viewer) { staff("VIEWER") }

  def staff(role)
    id = Operators.create(db, email: "ops-#{SecureRandom.hex(6)}@example.com", name: "Nadia #{role}", role:, actor: "spec")
                  .fetch("operator_id")
    { id:, token: Operators.open_session(db, operator_id: id, via: "spec").fetch("token") }
  end

  def context(who) = v1::StaffContext.new(session_token: who[:token], ip: "203.0.113.9")
  def ref(kind, id) = v1::CustomerRef.new(kind:, id:)

  def find(text, who: operator)
    service.find_customers(v1::FindCustomersRequest.new(staff: context(who), text:), nil)
  end

  def found(text, **) = find(text, **).matches.map { [it.customer.kind, it.customer.id] }

  def get(kind, id, who: operator)
    service.get_customer(v1::GetSupportCustomerRequest.new(staff: context(who), customer: ref(kind, id)), nil)
  end

  def stop(kind, id, product, who: operator, **)
    request = { key: SecureRandom.uuid, reason: "unusual_activity" }.merge(**)
    service.stop_product(v1::StopProductRequest.new(staff: context(who), customer: ref(kind, id), product:, **request), nil)
  end

  def allow_again(kind, id, stop_id, who: operator)
    service.allow_product(v1::AllowProductRequest.new(staff: context(who), customer: ref(kind, id), stop_id:), nil)
  end

  def product(customer, name) = customer.products.find { it.product == name }

  # A buyer with an account, a name and a verified wallet.
  def new_buyer(email: self.email, first_name: "Zoë", last_name: "#{tag}son")
    started = BuyerAccounts.start_sign_in(db, email:)
    id = BuyerAccounts.verify_sign_in(db, sign_in_id: started["sign_in_id"], code: started["code"]).dig("account", "buyer_id")
    Identity.submit_profile(db, actor: "spec", key: SecureRandom.uuid, buyer_id: id, first_name:, last_name:, country: "SG")
    { id:, wallet_id: new_wallet(balance: 50_00, owner_id: id) }
  end

  def named_shop(name)
    id = Merchants.create(db, actor: "spec", key: SecureRandom.uuid, name:, fee_bps: 0).fetch("merchant_id")
    Onboarding.verify_for_test(db, actor: "spec", key: SecureRandom.uuid, merchant_id: id)
    id
  end

  def events(who) = db[Audit::EVENTS].where(actor_id: who[:id]).exclude(action: "operator.signed_in").order(:occurred_at).all

  describe "finding someone" do
    it "finds a buyer by their address, the start of it, or either name, whatever the accents" do
      buyer = new_buyer
      [email, email.upcase, tag, "#{tag}@", "#{tag}son", "zoe #{tag}SON"].each do |text|
        expect(found(text)).to include(["buyer", buyer[:id]]), "did not find #{text}"
      end
      match = find(email).matches.first
      expect(match).to have_attributes(name: "Zoë #{tag}son", email:, stopped: false, matched_on: "email")
      expect(found("zoe #{tag}x")).to be_empty
    end

    it "finds a shop by part of its name and by the people behind it" do
      shop = named_shop("The #{tag} Bakery")
      Onboarding.submit_application(db, actor: "spec", key: SecureRandom.uuid, application: {
                                      merchant_id: other = new_merchant(verified: false), business_type: "company",
                                      legal_name: "Maple Ltd", country: "US", support_email: "help@#{tag}.example",
                                      representative: { first_name: "Rae", last_name: "#{tag}lin", email: "rae@#{tag}.example" }
                                    })
      expect(found("#{tag} bak")).to eq([["merchant", shop]])
      expect(find("#{tag} bak").matches.first.mode).to eq("TEST")
      ["rae #{tag}lin", "rae@#{tag}.example", "help@#{tag}"].each { |text| expect(found(text)).to eq([["merchant", other]]) }
    end

    it "follows an order, a payment and a refund to the buyer and the shop, by our number or the shop's" do
      buyer = new_buyer
      shop = named_shop("Shop #{tag}")
      order = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, intent: "CAPTURE", amount: usd(12_50),
                                merchant_reference: "Order-#{tag}").fetch("id")
      paid = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order, wallet_id: buyer[:wallet_id])
      refund = Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: paid.fetch("payment_id"),
                                  amount: usd(500)).fetch("id")

      both = [["buyer", buyer[:id]], ["merchant", shop]]
      [order, order.upcase, paid.fetch("payment_id"), refund, "ORDER-#{tag}"].each do |text|
        expect(found(text)).to eq(both), text
      end
      expect(find(refund).matches.first.record).to have_attributes(type: "refund", id: refund,
                                                                   amount: v1::Money.new(amount_minor: 500, currency: "USD"))
      expect(db[Refunds::TABLE].where(id: refund).get(:merchant_id)).to eq(shop)
    end

    it "finds what someone without an account paid, by the address on the receipt" do
      shop = named_shop("Shop #{tag}")
      order = new_order(shop, 700)
      Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id: order, payment_method_id: "pm_spec",
                                       receipt_email: "Guest@#{tag}.example")
      match = find("guest@#{tag}.example").matches.first
      expect(match).to have_attributes(customer: ref("merchant", shop), matched_on: "receipt_email")
      expect(match.record).to have_attributes(type: "order", id: order)
      expect(found("guest@#{tag}")).to be_empty
    end

    it "finds a customer by their own number, their wallet, or Stripe's number for them" do
      buyer = new_buyer
      db[BuyerAccounts::ACCOUNTS].where(buyer_id: buyer[:id]).update(stripe_customer_id: "cus_#{tag}")
      [buyer[:id], buyer[:wallet_id], "cus_#{tag}"].each { |text| expect(found(text)).to eq([["buyer", buyer[:id]]]), text }
      [SecureRandom.uuid, "cus_nobody", "pi_nobody", "ch_nobody", "acct_nobody"].each do |text|
        expect(found(text)).to be_empty, text
      end
    end

    it "takes what was typed as words, never as a pattern" do
      new_buyer
      expect(found("#{tag[0, 4]}%@")).to be_empty
      expect(found("%%%")).to be_empty
      expect(found("' OR 1=1 --")).to be_empty
      ["", " a ", "x" * 201].each { |text| expect { find(text) }.to raise_error(GRPC::InvalidArgument) }
    end

    it "says when there is more than it shows" do
      12.times { |i| named_shop("#{tag} branch #{i}") }
      response = find(tag)
      expect([response.matches.size, response.more]).to eq([10, true])
    end
  end

  describe "opening a customer" do
    it "says where a buyer stands" do
      buyer = new_buyer
      customer = get("buyer", buyer[:id])
      expect(customer).to have_attributes(name: "Zoë #{tag}son", email:, verification: "VERIFIED", country: "SG", may_act: true,
                                          details_hidden: false)
      expect(customer.balances.map { [it.bucket, it.amount.amount_minor] }).to eq([["wallet", 50_00]])
      expect(customer.products.map { [it.product, it.allowed] }).to eq([["top_up", true], ["send_money", true]])
      expect(customer.last_seen_at_unix).to be_within(60).of(Time.now.to_i)
    end

    it "says how much a buyer has saved, but not what for" do
      buyer = new_buyer
      pot = Savings.create(db, actor: "spec", key: SecureRandom.uuid, wallet_id: buyer[:wallet_id], name: "Divorce lawyer")
      Savings.move(db, actor: "spec", key: SecureRandom.uuid, wallet_id: buyer[:wallet_id], pot_id: pot[:id],
                       amount: Jwallet::Shared::Money.new(amount_minor: 20_00, currency: "USD"))
      customer = get("buyer", buyer[:id])
      expect(customer.balances.map { [it.bucket, it.amount.amount_minor] }).to eq([["wallet", 30_00], ["savings", 20_00]])
      expect(customer.to_s).not_to include("Divorce")
    end

    it "says what a buyer owes us" do
      buyer = new_buyer
      db[Wallet::Owed::DEBTS].insert(wallet_id: buyer[:wallet_id], amount: 1_200, currency: "USD")
      expect(get("buyer", buyer[:id]).balances.map { [it.bucket, it.amount.amount_minor] }).to include(["owed", 1_200])
    end

    it "says where a shop stands, and what is in its way" do
      shop = new_merchant(verified: false)
      customer = get("merchant", shop)
      expect(customer).to have_attributes(name: "Spec Shop", verification: "NOT_SUBMITTED", mode: "TEST")
      expect(product(customer, "receive_payouts")).to have_attributes(allowed: false, reasons: ["no_connected_account"])
      expect(product(customer, "accept_payments").allowed).to be(true)
    end

    it "shows what a shop has put aside for rewards, once there is any" do
      shop = new_merchant
      Funds::BUCKETS.each { |bucket| db.transaction { Funds.merchant_account(db, shop, bucket, "USD") } }
      buckets = -> { get("merchant", shop).balances.to_h { [it.bucket, it.amount.amount_minor] } }
      expect(buckets.call.keys).to eq(%w[available pending held reserved])
      db.transaction do
        aside = Rewards.account(db, shop, "USD")
        pending = Funds.merchant_pending_account(db, shop, "USD")
        Ledger.post(db, kind: "reward_earned", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                        entries: { pending => -500, aside => 500 })
      end
      expect(buckets.call).to include("pending" => -500, "rewards" => 500)
    end

    it "answers not found for a number that is nobody's, or not a number" do
      [["buyer", SecureRandom.uuid], ["merchant", SecureRandom.uuid], %w[buyer nope]].each do |kind, id|
        expect { get(kind, id) }.to raise_error(GRPC::NotFound)
      end
      expect { get("operator", operator[:id]) }.to raise_error(GRPC::InvalidArgument)
    end
  end

  describe "who may see and do what" do
    it "shortens a buyer's name and address for an operator who only views" do
      buyer = new_buyer
      hidden = { name: "Z. #{tag[0]}.", email: "#{tag[0]}***@example.com" }
      expect(find(email, who: viewer).matches.first).to have_attributes(**hidden)
      expect(get("buyer", buyer[:id], who: viewer)).to have_attributes(**hidden, details_hidden: true, may_act: false)
    end

    it "lets a viewer change nothing, and records that they tried" do
      buyer = new_buyer
      expect { stop("buyer", buyer[:id], "send_money", who: viewer) }.to raise_error(GRPC::PermissionDenied)
      stop_id = product(stop("buyer", buyer[:id], "send_money"), "send_money").stops.first.id
      expect { allow_again("buyer", buyer[:id], stop_id, who: viewer) }.to raise_error(GRPC::PermissionDenied)
      expect(Identity.policy(db, buyer[:id]).restricted?("send_money")).to be(true)
      expect(events(viewer).map { it[:action] }).to eq(%w[customer.change_refused] * 2)
    end

    it "answers nothing without a live session" do
      nobody = { token: "ops_ended" }
      buyer = new_buyer
      [-> { find(email, who: nobody) }, -> { get("buyer", buyer[:id], who: nobody) },
       -> { stop("buyer", buyer[:id], "top_up", who: nobody) }].each { |call| expect(&call).to raise_error(GRPC::Unauthenticated) }
    end

    it "records who was shown to whom, but not what was typed" do
      buyer = new_buyer
      find("#{tag}son")
      get("buyer", buyer[:id])
      searched, opened = events(operator)
      expect([searched[:action], opened[:action]]).to eq(%w[customer.searched customer.opened])
      expect(searched[:details].to_s).to include("buyer:#{buyer[:id]}", "Nadia OPERATOR")
      expect(searched.to_s).not_to include(tag)
      expect(opened).to include(target: "buyer:#{buyer[:id]}", ip: "203.0.113.9")
    end
  end

  describe "stopping and allowing" do
    it "stops a buyer sending money, says who and why, and undoes it" do
      buyer = new_buyer
      customer = stop("buyer", buyer[:id], "send_money", note: " Card reported stolen ")
      stopped = product(customer, "send_money")
      expect(stopped.allowed).to be(false)
      expect(stopped.stops.first).to have_attributes(reason: "unusual_activity", note: "Card reported stolen",
                                                     stopped_by: "Nadia OPERATOR")
      expect(find(email).matches.first.stopped).to be(true)
      expect do
        Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: buyer[:wallet_id], to_wallet_id: new_wallet,
                            amount: usd(100))
      end
        .to raise_error(Identity::LimitExceeded)

      2.times { expect(product(allow_again("buyer", buyer[:id], stopped.stops.first.id), "send_money").allowed).to be(true) }
      expect(events(operator).map { it[:action] }).to include("buyer.restricted", "buyer.restriction_lifted")
      expect(events(operator).to_s).not_to include("stolen")
    end

    it "stops a shop taking payments until it is allowed again" do
      shop = new_merchant
      stopped = product(stop("merchant", shop, "accept_payments"), "accept_payments")
      expect { new_order(shop, 1000) }.to raise_error(Onboarding::NotEligible)
      expect(stopped.reasons).to be_empty
      allow_again("merchant", shop, stopped.stops.first.id)
      expect { new_order(shop, 1000) }.not_to raise_error
    end

    it "stops once however often the same request arrives" do
      shop = new_merchant
      key = SecureRandom.uuid
      2.times { stop("merchant", shop, "receive_payouts", key:) }
      expect(product(get("merchant", shop), "receive_payouts").stops.size).to eq(1)
    end

    it "refuses an unknown reason or product, a long note, and nobody" do
      buyer = new_buyer
      expect { stop("buyer", buyer[:id], "top_up", reason: "fraudster") }.to raise_error(GRPC::InvalidArgument)
      expect { stop("buyer", buyer[:id], "accept_payments") }.to raise_error(GRPC::InvalidArgument)
      expect { stop("buyer", buyer[:id], "top_up", note: "x" * 501) }.to raise_error(GRPC::InvalidArgument)
      expect { stop("buyer", SecureRandom.uuid, "top_up") }.to raise_error(GRPC::NotFound)
    end

    it "undoes a stop only on the customer it belongs to" do
      buyer = new_buyer
      stop_id = product(stop("buyer", buyer[:id], "top_up"), "top_up").stops.first.id
      expect { allow_again("buyer", new_buyer(email: "b#{email}")[:id], stop_id) }.to raise_error(GRPC::NotFound)
      expect { allow_again("merchant", new_merchant, stop_id) }.to raise_error(GRPC::NotFound)
      expect(Identity.policy(db, buyer[:id]).restricted?("top_up")).to be(true)
    end
  end
end
