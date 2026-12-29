# frozen_string_literal: true

require_relative "../../../spec/spec_helper"

# Scoring without a database: what is known goes in, an answer comes out.
RSpec.describe Risk::Judge do
  def now = Time.utc(2027, 3, 1, 12)
  def minute = 60
  def day = 86_400
  def ids = @ids ||= Hash.new { |all, name| all[name] = SecureRandom.uuid }

  def attempt(operation, dollars, **given)
    people = { "transfer" => { counterparty_id: ids[:friend] }, "payout" => { buyer_id: nil } }.fetch(operation, {})
    Risk::Attempt.build(id: SecureRandom.uuid, operation:, amount: dollars * 100, buyer_id: ids[:buyer], at: now,
                        merchant_id: (ids[:shop] unless operation == "transfer"), address_key: "home", device_key: "laptop",
                        **people, **given)
  end

  def past(operation, dollars, ago, **given)
    Risk::Past.new(operation:, amount: dollars * 100, seconds: (now - ago).to_f, action: "ALLOW", enforced: true, outcome: nil,
                   buyer_id: ids[:buyer], counterparty_id: nil, card_key: nil, device_key: nil, sale_id: nil, **given)
  end

  def picture(rows = {}, **known)
    Risk::Picture.empty.with(rows:, account_opened_at: now - (200 * 86_400), recipient_opened_at: now - (200 * 86_400),
                             shop_opened_at: now - (200 * 86_400), **known)
  end

  def judge(attempt, picture, rules: []) = described_class.call(attempt, picture, Risk::Signals.from(attempt, picture), rules:)
  def fired(verdict) = verdict.reasons.map { it["rule"] }

  it "lets everyday payments through without a word" do
    usual = [past("wallet_payment", 40, 3 * day), past("card_payment", 25, 9 * day), past("top_up", 100, 12 * day)]
    %w[card_payment wallet_payment top_up transfer].each do |operation|
      verdict = judge(attempt(operation, 60, card_key: "pm_1"), picture({ buyer: usual }))
      expect(verdict).to have_attributes(action: "ALLOW", score: 0, reasons: [])
    end
  end

  describe "trying out stolen cards" do
    it "stops the fifth card from one browser, whoever is signed in" do
      tried = (1..4).map { past("card_payment", 5, it * minute, card_key: "pm_#{it}", buyer_id: SecureRandom.uuid) }
      verdict = judge(attempt("card_payment", 5, card_key: "pm_5"), picture({ device: tried }))
      expect(verdict.action).to eq("BLOCK")
      expect(verdict.reasons.first).to include("rule" => "many_cards", "text" => "5 different cards tried in 10 minutes")
    end

    it "does not count one card again and again" do
      tried = (1..6).map { past("card_payment", 5, it * minute, card_key: "pm_1") }
      expect(judge(attempt("card_payment", 5, card_key: "pm_1"), picture({ buyer: tried })).action).to eq("ALLOW")
    end

    it "leaves a busy market alone, where everybody shares an address" do
      others = (1..30).map { past("card_payment", 12, it * 15, card_key: "pm_#{it}", buyer_id: nil) }
      guest = attempt("card_payment", 12, buyer_id: nil, card_key: "pm_x", device_key: "own phone")
      expect(judge(guest, picture({ address: others, shop: others }, account_opened_at: nil)).action).to eq("ALLOW")
    end

    it "stops guests after eight declines from one address, and offers signing in" do
      declined = (1..8).map { past("card_payment", 1, it * minute, card_key: "pm_#{it}", buyer_id: nil, outcome: "DECLINED") }
      guest = attempt("card_payment", 1, buyer_id: nil, card_key: "pm_9", device_key: nil)
      expect(judge(guest,
                   picture({ address: declined }, account_opened_at: nil))).to have_attributes(action: "BLOCK", sign_in: true)
    end

    describe "at a cafe where everybody uses one Wi-Fi" do
      def failed(count, **given)
        (1..count).map { past("card_payment", 5, it * minute, card_key: "pm_#{it}", buyer_id: nil, outcome: "DECLINED", **given) }
      end

      def fresh_browsers(count) = failed(count).map.with_index { |row, n| row.with(device_key: "browser #{n}") }
      def guest(**) = attempt("card_payment", 5, buyer_id: nil, card_key: "pm_x", device_key: "own phone", **)
      def newcomers(rows) = picture(rows, account_opened_at: nil)

      it "stops only the person whose cards are declined" do
        bad_luck = failed(9, device_key: "their phone")
        expect(judge(guest, newcomers({ address: bad_luck }))).to have_attributes(action: "ALLOW", score: 0)
        theirs = newcomers({ address: bad_luck, device: bad_luck })
        expect(judge(guest(device_key: "their phone"), theirs).action).to eq("BLOCK")
      end

      it "does not mind a few declined guests among many whose cards work" do
        paid = (1..8).map { past("card_payment", 5, it * minute, card_key: "ok_#{it}", buyer_id: nil, device_key: "phone #{it}") }
        expect(judge(guest, newcomers({ address: paid + fresh_browsers(8) })).score).to eq(0)
      end

      it "forgives a browser once a card of its works" do
        rows = failed(4).flat_map do |row|
          phone = "phone #{row.card_key}"
          [row.with(device_key: phone), row.with(device_key: phone, outcome: nil, card_key: "other #{row.card_key}")]
        end
        expect(judge(guest, newcomers({ address: rows })).score).to eq(0)
      end

      it "still stops a thief there who cleans the browser for every card" do
        verdict = judge(guest, newcomers({ address: fresh_browsers(4) }))
        expect(verdict).to have_attributes(action: "BLOCK", sign_in: true)
        expect(judge(attempt("top_up", 5, card_key: "pm_x"), newcomers({ address: fresh_browsers(8) })).action).to eq("HOLD")
      end

      it "lets the counter go on through all of it, and through an attack on the shop's pages" do
        attack = fresh_browsers(15).map.with_index { |row, n| row.with(seconds: (now - (n * 20)).to_f) }
        rows = { address: attack, shop: attack }
        expect(judge(guest, newcomers(rows)).action).to eq("BLOCK")
        expect(judge(guest(sale_id: ids[:sale]), newcomers(rows))).to have_attributes(action: "ALLOW", score: 0)
      end

      it "stops one sale on which card after card is tried, whatever the browser" do
        rows = { sale: fresh_browsers(4).map { it.with(sale_id: ids[:sale]) } }
        expect(judge(guest(sale_id: ids[:sale]), newcomers(rows)).action).to eq("BLOCK")
      end

      it "does not close the counter because of one sale, but does when most sales there are declined" do
        one_sale = failed(15, sale_id: ids[:bad_sale]).map.with_index { |row, n| row.with(seconds: (now - (n * 20)).to_f) }
        expect(judge(guest(sale_id: ids[:sale]), newcomers({ shop: one_sale })).score).to eq(0)
        many = one_sale.map { it.with(sale_id: SecureRandom.uuid) }
        expect(fired(judge(guest(sale_id: ids[:sale]), newcomers({ shop: many })))).to eq(["shop_card_testing"])
      end

      it "lets a tablet on the counter take one customer's card after another" do
        served = (1..9).map { past("card_payment", 5, it * minute, card_key: "ok_#{it}", buyer_id: nil) }
        expect(judge(guest(sale_id: ids[:sale]), newcomers({ device: served })).score).to eq(0)
        expect(judge(guest(sale_id: ids[:sale]), newcomers({ device: failed(4) })).action).to eq("BLOCK")
      end
    end

    it "asks guests to sign in while a shop is used to try cards, and lets signed-in customers pay" do
      attack = (1..15).map do |n|
        past("card_payment", 1, n * 20, card_key: "pm_#{n}", buyer_id: nil, outcome: n > 3 ? "DECLINED" : nil)
      end
      guest = attempt("card_payment", 30, buyer_id: nil, card_key: "pm_x", address_key: "elsewhere", device_key: "other")
      verdict = judge(guest, picture({ shop: attack }, account_opened_at: nil))
      expect(verdict).to have_attributes(action: "BLOCK", sign_in: true)
      expect(fired(verdict)).to eq(["shop_card_testing"])
      expect(judge(attempt("card_payment", 30, card_key: "pm_x"), picture({ shop: attack })).action).to eq("ALLOW")
    end
  end

  describe "somebody else in the account" do
    let(:known) { { first_device_at: now - (90 * day), device_seen_at: now - minute } }
    let(:usual) { [past("transfer", 40, 5 * day), past("transfer", 60, 9 * day), past("transfer", 20, 20 * day)] }

    it "holds a large transfer to a stranger from a new browser" do
      verdict = judge(attempt("transfer", 400), picture({ buyer: usual }, **known))
      expect(verdict.action).to eq("HOLD")
      expect(fired(verdict)).to contain_exactly("new_device_new_person_large", "far_more_than_usual")
    end

    it "does not hold a small one, or one to somebody they know" do
      expect(judge(attempt("transfer", 30), picture({ buyer: usual }, **known)).action).to eq("ALLOW")
      expect(judge(attempt("transfer", 400), picture({ buyer: usual }, sent_before: true, **known)).action).to eq("ALLOW")
    end

    it "knows a session that was carried to a browser nobody signed in from" do
      signals = Risk::Signals.from(attempt("transfer", 10), picture(first_device_at: now - day, device_seen_at: nil))
      expect(signals["new_device"]).to be(true)
      nowhere = attempt("transfer", 10, device_key: nil, address_key: nil)
      expect(Risk::Signals.from(nowhere, picture(first_device_at: now - day))["new_device"]).to be(false)
    end
  end

  it "never blocks a transfer on its score alone, because there is no other way to send it" do
    strangers = (1..8).map { past("transfer", 9, it, buyer_id: SecureRandom.uuid) }
    rows = { buyer: (1..20).map { past("transfer", 90, it * 10) }, device: strangers }
    verdict = judge(attempt("transfer", 900), picture(rows, first_device_at: now - day, account_opened_at: now - day))
    expect(verdict).to have_attributes(action: "HOLD", score: 100)
  end

  it "holds card money sent straight on by a new account" do
    topped_up = [past("top_up", 400, 10 * minute, card_key: "pm_1")]
    verdict = judge(attempt("transfer", 390), picture({ buyer: topped_up }, account_opened_at: now - 3600))
    expect(verdict.action).to eq("HOLD")
    expect(fired(verdict)).to include("card_money_straight_out", "new_account_large")
  end

  it "holds a payout when one customer made most of a new shop's sales" do
    sales = (1..4).map { past("card_payment", 500, it * 3600, card_key: "pm") }
    verdict = judge(attempt("payout", 1900), picture({ shop: sales }, shop_opened_at: now - (4 * day)))
    expect(verdict.action).to eq("HOLD")
    expect(fired(verdict)).to contain_exactly("new_shop_large_payout", "one_customer")
  end

  describe "what comes before the score" do
    let(:sender) { attempt("transfer", 5).buyer_id }
    let(:racing) { { buyer: (1..20).map { past("transfer", 90, it * 10) } } }

    def entry = ->(treatment, value = sender) { [{ "kind" => "buyer", "value" => value, "treatment" => treatment }] }

    it "stops the blocked, waves the trusted through, and lets blocked win" do
      expect(judge(attempt("transfer", 5), picture(entries: entry["BLOCK"])).action).to eq("BLOCK")
      expect(judge(attempt("transfer", 5), picture(racing, entries: entry["TRUST"])).action).to eq("ALLOW")
      expect(judge(attempt("transfer", 5), picture(entries: entry["TRUST"] + entry["BLOCK"])).action).to eq("BLOCK")
    end

    it "trusts only who acts, and not from a new browser" do
      somebody_else = picture(racing, entries: entry["TRUST", SecureRandom.uuid])
      expect(judge(attempt("transfer", 5), somebody_else).action).to eq("HOLD")
      carried_off = picture(racing, entries: entry["TRUST"], first_device_at: now - (30 * day), device_seen_at: now - minute)
      expect(judge(attempt("transfer", 5), carried_off).action).to eq("HOLD")
    end

    it "remembers what staff declined" do
      expect(judge(attempt("transfer", 5), picture(declined_before: true)).action).to eq("BLOCK")
    end

    it "keeps to a shop's limit for guests" do
      guest = attempt("card_payment", 80, buyer_id: nil, card_key: "pm")
      expect(judge(guest, picture(guest_limit: 50_00))).to have_attributes(action: "BLOCK", sign_in: true)
      expect(judge(guest, picture(guest_limit: 80_00)).action).to eq("ALLOW")
      expect(judge(attempt("card_payment", 80, card_key: "pm"), picture(guest_limit: 50_00)).action).to eq("ALLOW")
    end

    it "applies staff rules before the score, the strictest first" do
      rule = lambda do |action, signal, op, value|
        Risk::CustomRules::Rule.new(id: SecureRandom.uuid, name: "Large transfers", operation: "transfer", action:,
                                    conditions: [{ "signal" => signal, "op" => op, "value" => value }])
      end
      large = rule.call("HOLD", "amount", "at_least", 100_00)
      allow = rule.call("ALLOW", "amount", "at_least", 1)
      expect(judge(attempt("transfer", 100), picture, rules: [allow, large])).to have_attributes(action: "HOLD")
      expect(judge(attempt("transfer", 99), picture, rules: [large]).action).to eq("ALLOW")
      expect(judge(attempt("wallet_payment", 100), picture, rules: [large]).action).to eq("ALLOW")
      unknown = rule.call("BLOCK", "shop_sales", "at_most", 5)
      expect(judge(attempt("transfer", 5), picture, rules: [unknown]).action).to eq("ALLOW")
    end
  end

  it "is stricter or more relaxed as the shop chooses, but never for a clean payment" do
    tried = (1..2).map { past("card_payment", 5, it * minute, card_key: "pm_#{it}") }
    paying = attempt("card_payment", 5, card_key: "pm_3")
    expect(judge(paying, picture({ buyer: tried }, strictness: "STANDARD")).action).to eq("ALLOW")
    expect(judge(paying, picture({ buyer: tried }, strictness: "STRICT")).action).to eq("HOLD")
    expect(judge(attempt("card_payment", 5, card_key: "pm"), picture(strictness: "STRICT")).score).to eq(0)
  end

  it "explains every rule in words, and every signal has a name" do
    everything = Risk::Signals::NAMES.keys.to_h { [it, 100_000_00] }
    Risk::OPERATIONS.each do |operation|
      Risk::Rules.firing(operation, everything).to_h.each_value { |text| expect(text).to match(/\A[A-Z0-9$].{8,}[^.]\z/) }
    end
    known = picture({ shop: [past("card_payment", 5, 60, card_key: "x")] })
    signals = Risk::OPERATIONS.flat_map { Risk::Signals.from(attempt(it, 5, card_key: "pm"), known).keys }
    expect(signals.uniq - Risk::Signals::NAMES.keys).to be_empty
  end

  it "scores what comes without a card, such as money from a bank account" do
    expect(judge(attempt("top_up", 100), picture)).to have_attributes(action: "ALLOW", score: 0)
    Risk::OPERATIONS.each { |operation| expect(Risk::Rules.firing(operation, { "amount" => 5 })).to eq([]) }
  end

  it "falls back on the amount alone" do
    decide = ->(operation, dollars) { Risk::Fallback.call(attempt(operation, dollars)).action }
    expect([decide["card_payment", 200], decide["card_payment", 201]]).to eq(%w[ALLOW HOLD])
    expect([decide["wallet_payment", 500], decide["transfer", 201], decide["payout", 1]]).to eq(%w[ALLOW HOLD HOLD])
  end
end
