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

  it "formats money by currency" do
    format = Jwallet::Mailer::Format
    expect(format.money(1_234_567, "USD")).to eq("$12,345.67")
    expect(format.money(5, "SGD")).to eq("S$0.05")
    expect(format.money(1_500, "JPY")).to eq("¥1,500")
    expect(format.money(1_234, "KWD")).to eq("KWD 1.234")
    expect(format.money(-250, "CHF")).to eq("-CHF 2.50")
  end
end
