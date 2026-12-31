# frozen_string_literal: true

# Beside the packs, not in funds: it plays payments and disputes to the end.
RSpec.describe Payouts::Statement, :db do
  let(:shop) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 100_000) }

  around do |example|
    previous = Payouts.destination_lookup
    Payouts.destination_lookup = ->(_db, _id) { { stripe_account_id: "acct_spec", eligible: true, reasons: [] } }
    example.run
  ensure
    Payouts.destination_lookup = previous
  end

  def pay(amount, reference = "")
    order = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, intent: "CAPTURE", amount: usd(amount),
                              merchant_reference: reference)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order["id"], wallet_id: buyer)
  end

  def refund(payment, amount)
    Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: payment["payment_id"], amount: usd(amount))
  end

  def release = Funds.release_pending(db, merchant_id: shop, currency: "USD")
  def payout = Payouts.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, currency: "USD")
  def lines(payout, **) = Payouts.transactions(db, payout["payout_id"], **)[1]
  def summary(payout) = Payouts.summary(db, payout["payout_id"])

  def expect_to_add_up(payout)
    parts = summary(payout)
    amounts = parts.except("payment_count", "transaction_count").values
    expect(amounts.sum).to eq(payout["amount_minor"])
    expect(lines(payout).sum { it["net_minor"] }).to eq(payout["amount_minor"])
    expect(lines(payout).size).to eq(parts["transaction_count"])
  end

  # What Stripe says of a dispute over the payment once it has withdrawn the money.
  def stripe_dispute(payment, amount)
    allow(Payments::CardPayments).to receive(:card_payment_for_intent)
      .and_return("payment_id" => payment["payment_id"], "merchant_id" => shop, "amount_minor" => amount, "currency" => "USD")
    { "id" => "dp_#{SecureRandom.hex(8)}", "object" => "dispute", "amount" => amount, "currency" => "usd", "charge" => "ch_1",
      "payment_intent" => "pi_#{SecureRandom.hex(8)}", "reason" => "fraudulent", "status" => "needs_response",
      "created" => Time.now.to_i, "balance_transactions" => [{ "id" => "txn_w", "amount" => -amount, "fee" => 1_500 }] }
  end

  it "keeps the summary of a large payout, until the payout itself gives something back" do
    stub_const("Payouts::Statement::MANY", 2)
    3.times { pay(1_000) }
    release
    paid_out = payout
    first = summary(paid_out)
    expect(first).to include("payments_minor" => 3_000, "fees_minor" => -87, "payment_count" => 3)

    kept = db[described_class::SUMMARIES].where(payout_id: paid_out["payout_id"])
    expect(kept.count).to eq(1)
    expect(summary(paid_out)).to eq(first)
    kept.update(made_with: "10  ")
    expect(summary(paid_out)).to eq(first)
    expect_to_add_up(paid_out)
  end

  it "opens a day's release into its sales, fees and refunds" do
    first = pay(10_000, "HM-1")
    second = pay(333, "HM-2")
    refund(first, 2_500)
    release

    paid_out = payout

    expect(lines(paid_out)).to match(
      [include("type" => "payment", "amount_minor" => 10_000, "fee_minor" => 290, "net_minor" => 9_710,
               "merchant_reference" => "HM-1", "order_id" => first["order_id"], "source_id" => first["payment_id"]),
       include("type" => "payment", "amount_minor" => 333, "fee_minor" => 10, "net_minor" => 323,
               "order_id" => second["order_id"]),
       include("type" => "refund", "amount_minor" => -2_500, "fee_minor" => 0, "order_id" => first["order_id"],
               "merchant_reference" => "HM-1")]
    )
    expect(summary(paid_out)).to eq("payments_minor" => 10_333, "fees_minor" => -300, "refunds_minor" => -2_500,
                                    "rewards_minor" => 0, "prepaid_minor" => 0,
                                    "disputes_minor" => 0, "held_minor" => 0, "carried_over_minor" => 0,
                                    "kept_minor" => 0, "other_minor" => 0,
                                    "payment_count" => 2, "transaction_count" => 3)
    expect_to_add_up(paid_out)
  end

  it "keeps money set aside for rewards apart from the sales that earned them" do
    Rewards.set_program(db, merchant_id: shop, actor: "spec",
                            terms: { kind: "CASHBACK", currency: "USD", percent_bps: 500, min_purchase: 0, expiry_months: 6 })
    sale = pay(10_000, "HM-1")
    release
    first = payout
    expect(lines(first).map { it.values_at("type", "amount_minor", "fee_minor", "merchant_reference") })
      .to contain_exactly(["payment", 10_000, 290, "HM-1"], ["reward", -500, 0, "HM-1"])
    expect(summary(first)).to include("payments_minor" => 10_000, "fees_minor" => -290, "rewards_minor" => -500,
                                      "payment_count" => 1)
    expect_to_add_up(first)

    pay(20_000)
    refund(sale, 10_000)
    release
    second = payout
    expect(lines(second).map { it.values_at("type", "net_minor") }).to include(["reward_returned", 500], ["refund", -10_000])
    expect(summary(second)).to include("rewards_minor" => -500)
    expect_to_add_up(second)
  end

  describe "a payout the shop asks for" do
    let(:bank) { { id: "ba_1", kind: "bank_account", name: "First Bank", last4: "6789", instant: true, since: Time.now - 60 } }

    before do
      Payouts.destination_lookup = ->(_db, _id) { { stripe_account_id: "acct_spec", eligible: true, reasons: [], bank: } }
      pay(1_000)
      release
      proof = payout["payout_id"]
      Payouts.record_transfer(db, payout_id: proof, stripe_transfer_id: "tr_#{SecureRandom.hex(8)}")
      sent = Payouts.record_payout_sent(db, payout_id: proof, stripe_payout_id: "po_#{SecureRandom.hex(8)}")
      Payouts.mark_paid(db, payout_id: proof, stripe_payout_id: sent["stripe_payout_id"])
      pay(10_000)
      release
    end

    def ask(gross, method, fee)
      Payouts.request(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, currency: "USD", gross:, method:, fee:)
    end

    it "has lines for the instant fee and for what stays in the balance, which the next payout carries over" do
      fast = ask(4_000, "INSTANT", 60)

      expect(lines(fast)).to contain_exactly(
        include("type" => "payment", "net_minor" => 9_710),
        include("type" => "payout_fee", "amount_minor" => 0, "fee_minor" => 60, "net_minor" => -60),
        include("type" => "kept", "net_minor" => -5_710, "source_id" => fast["payout_id"])
      )
      expect(summary(fast)).to include("payments_minor" => 10_000, "fees_minor" => -350, "kept_minor" => -5_710)
      expect_to_add_up(fast)

      rest = payout
      expect(lines(rest)).to match([include("type" => "carried_over", "net_minor" => 5_710, "source_id" => fast["payout_id"])])
      expect(summary(rest)).to include("carried_over_minor" => 5_710, "payment_count" => 0)
      expect_to_add_up(rest)
    end

    it "still adds up when the bank turns it down and the fee goes back" do
      slow = ask(4_000, "INSTANT", 60)
      Payouts.downgrade(db, payout_id: slow["payout_id"], failure_code: "could_not_process")

      expect(lines(slow).map { it["type"] }).to contain_exactly("payment", "kept", "kept")
      expect_to_add_up(slow)
      rest = payout
      expect(lines(rest).map { it["type"] }).to contain_exactly("carried_over", "payout_fee_returned")
      expect_to_add_up(rest)
    end

    it "pages through its own lines too" do
      fast = ask(4_000, "INSTANT", 60)
      seen = []
      while (line = lines(fast, limit: 1, starting_after: seen.last)[0])
        seen << line["id"]
      end
      expect(seen).to eq(lines(fast).map { it["id"] })
    end
  end

  it "shows what a rolling reserve kept, and gave back in a later payout" do
    Funds.set_reserve_policy(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, reserve_bps: 1_000, reserve_days: 0)
    pay(10_000)
    release
    first = payout
    expect(lines(first).last).to include("type" => "reserve", "net_minor" => -971, "order_id" => "")
    expect_to_add_up(first)

    Jwallet::Shared::Db.transaction(db) { Funds.release_hold!(db, hold_id: db[Funds::HOLDS].where(merchant_id: shop).get(:id)) }
    second = payout
    expect(lines(second)).to match([include("type" => "reserve_released", "net_minor" => 971)])
    expect(summary(second)).to include("held_minor" => 971, "payment_count" => 0)
    expect_to_add_up(second)
  end

  it "names the order behind a dispute, its fee and the money that comes back when it is won" do
    disputed = pay(4_000, "HM-9")
    release
    pay(20_000)
    dispute = stripe_dispute(disputed, 4_000)
    dispute_id = Disputes.apply_stripe_dispute(db, dispute:)["dispute_id"]
    release
    first = payout
    about_it = lines(first).select { it["type"].start_with?("dispute") }
    expect(about_it.map { it.values_at("type", "net_minor", "merchant_reference") })
      .to contain_exactly(["dispute", -3_884, "HM-9"], ["dispute", -116, "HM-9"], ["dispute_fee", -1_500, "HM-9"])
    expect(about_it.map { it["source_id"] }).to all(eq(dispute_id))
    expect(summary(first)).to include("disputes_minor" => -5_500, "payments_minor" => 24_000)
    expect_to_add_up(first)

    dispute["balance_transactions"] << { "id" => "txn_r", "amount" => 4_000, "fee" => 0 }
    Disputes.apply_stripe_dispute(db, dispute: dispute.merge("status" => "won"))
    release
    second = payout
    expect(lines(second).map { it["type"] }.uniq).to eq(["dispute_released"])
    expect(summary(second)).to include("disputes_minor" => 4_000)
    expect_to_add_up(second)
  end

  it "carries a payout the bank sent back into the next one" do
    pay(1_000)
    release
    failed = payout["payout_id"]
    Payouts.mark_failed(db, payout_id: failed, failure_code: "account_closed")
    Payouts.release(db, payout_id: failed)

    again = payout
    expect(lines(again)).to match([include("type" => "payout_returned", "net_minor" => 971, "source_id" => failed)])
    expect(summary(again)).to include("other_minor" => 971)
    expect_to_add_up(again)
  end

  it "pages oldest first without losing or repeating a line, and refuses a cursor from elsewhere" do
    payments = Array.new(5) { pay(100 + it) }
    release
    paid_out = payout
    id = paid_out["payout_id"]

    seen = []
    loop do
      _, page, more = Payouts.transactions(db, id, limit: 2, starting_after: seen.last&.fetch("id"))
      seen += page
      break unless more
    end
    expect(seen.map { it["source_id"] }).to eq(payments.map { it["payment_id"] })

    pay(500)
    release
    other = payout
    stranger = lines(other).first["id"]
    [stranger, SecureRandom.uuid, "nonsense"].each do |cursor|
      expect { lines(paid_out, starting_after: cursor) }.to raise_error(Payouts::InvalidRequest, /starting_after/)
    end
    expect { lines(paid_out, limit: 1_001) }.to raise_error(Payouts::InvalidRequest, /limit/)
  end
end
