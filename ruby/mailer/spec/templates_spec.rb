# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Mailer::Templates do
  def render(name, **changes)
    data = Jwallet::Mailer::Samples::DATA.fetch(name).merge(changes.transform_keys(&:to_s))
    Jwallet::Mailer.render(name, data, id: "1", to: "ana@example.com")
  end

  it "has a sample for every template" do
    expect(Jwallet::Mailer::Samples::DATA.keys).to match_array(described_class::ALL.keys)
  end

  Jwallet::Mailer::Samples::DATA.each_key do |name|
    it "writes #{name} in HTML and text, without emoji" do
      message = render(name)
      expect(message.subject.length).to be_between(10, 78)
      expect(message.preview).not_to be_empty
      expect(message.text).not_to match(/<\w/)
      expect(message.html.bytesize).to be < 100_000 # Gmail cuts longer ones off
      expect(message.html + message.text + message.subject).not_to match(/\p{Extended_Pictographic}/)
    end
  end

  it "escapes what other people typed" do
    message = render("receipt", merchant: '<img src=x onerror="alert(1)">', merchant_reference: "A&B")
    expect(message.html).to include("&lt;img src=x onerror=&quot;alert(1)&quot;&gt;", "A&amp;B")
    expect(message.html).not_to include("<img src=x")
  end

  it "keeps a name with line breaks out of the subject header" do
    expect(render("receipt",
                  merchant: "Shop\r\nBcc: all@example.com").subject).to eq("Your receipt from Shop Bcc: all@example.com")
  end

  it "shows a single payment method in one row" do
    text = render("receipt",
                  payments: [{ "method" => "CARD", "amount_minor" => 12_850, "brand" => "visa", "last4" => "4242" }]).text
    expect(text).to include("Paid with: Visa ending 4242")
  end

  it "shows the tax inside by rate, and the shop's number only with it" do
    taxes = [{ "name" => "GST", "percent_ppm" => 90_000, "amount_minor" => 100 },
             { "name" => "Food", "percent_ppm" => 88_750, "amount_minor" => 5 }]
    text = render("receipt", taxes:, tax_number: "M-1").text
    expect(text).to include("Includes GST 9%: $1.00", "Includes Food 8.875%: $0.05", "Tax number: M-1")
    expect(render("receipt", taxes: nil, tax_number: nil).text).not_to include("Tax number")
  end

  it "keeps a reward for someone without an account, or says it is in their wallet" do
    waiting = render("reward_kept")
    expect(waiting.subject).to eq("You earned $0.45 back at #{Jwallet::Mailer::Samples::DATA.dig('reward_kept', 'merchant')}")
    expect(waiting.text).to include("within 30 days", "Keep my reward")
    stamp = render("reward_kept", kind: "STAMPS", every: 10, days: nil)
    expect(stamp.subject).to include("a stamp")
    expect(stamp.text).to include("Visit number 10 is on them", "Open your wallet")
  end

  it "shows what a reward covered, and what came back to it" do
    wallet = { "method" => "WALLET", "amount_minor" => 350 }
    text = render("receipt", amount_minor: 350, reward_minor: 450, payments: [wallet]).text
    expect(text).to include("Price: $8.00", "Your reward: -$4.50", "Paid with: Wallet balance")
    free = render("receipt", amount_minor: 0, reward_minor: 450, payments: [wallet.merge("amount_minor" => 0)]).text
    expect(free).to include("Your reward: -$4.50")
    expect(free).not_to include("Paid with")
    refund = { method: "WALLET", currency: "USD" }
    expect(render("refund", **refund, amount_minor: 350, reward_minor: 450).text).to include("Back to your reward: $4.50")
    expect(render("refund", **refund, amount_minor: 0, reward_minor: 450).subject).to end_with("is back")
  end

  it "says which shop is writing and how to stop it" do
    message = render("shop_message", body: "One\n\n<b>Two</b>")
    expect(message.text).to include("Hi Ines,", "/pay/sample2345", "Stop messages from", "/stop/sample")
    expect(message.html).to include("&lt;b&gt;Two&lt;/b&gt;")
    expect(render("shop_message", link_code: nil, name: nil).text).not_to match(%r{/pay/|Hi })
  end

  it "tells a customer what they have waiting at the shop" do
    expect(render("shop_message").text).to match(/You have \$4\.50 waiting to spend at .+\. Yours until \d+ \w+ \d{4}\./)
    card = { "credit" => 0, "stamps" => 3, "needed" => 9, "reward" => 500, "currency" => "USD" }
    expect(render("shop_message", reward: card).text).to include("You have 3 of 9 stamps on your card.", "up to $5.00")
    expect(render("shop_message", reward: nil).text).not_to include("You have")
  end

  it "formats money by currency" do
    format = Jwallet::Mailer::Format
    expect(format.money(1_234_567, "USD")).to eq("$12,345.67")
    expect(format.money(5, "SGD")).to eq("S$0.05")
    expect(format.money(1_500, "JPY")).to eq("¥1,500")
    expect(format.money(1_234, "KWD")).to eq("KWD 1.234")
    expect(format.money(-250, "CHF")).to eq("-CHF 2.50")
  end

  it "says in words how a shop did next to the period before" do
    said = ->(now, was) { render("sales_report", sales_minor: now, before_minor: was).text }
    expect(said.call(15_000, 10_000)).to include("50% more than the week before.")
    expect(said.call(9_000, 10_000)).to include("10% less than")
    expect(said.call(320_000, 10_000)).to include("32 times the week before.")
    expect(said.call(10_000, 0)).to include("Nothing was sold the week before.")
  end
end
