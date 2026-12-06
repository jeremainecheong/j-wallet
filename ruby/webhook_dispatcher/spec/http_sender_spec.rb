# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::HttpSender do
  subject(:sender) { described_class.new(resolver: ->(_) { ["93.184.216.34"] }) }

  let(:url) { "https://shop.example/hooks" }

  it "posts the body with the given headers and reports success on 2xx" do
    stub = stub_request(:post, url).with(body: "{}",
                                         headers: { "JWallet-Event-Id" => "e1",
                                                    "Content-Type" => "application/json" })
                                   .to_return(status: 204)
    result = sender.post(url, "{}", "JWallet-Event-Id" => "e1")
    expect(stub).to have_been_requested
    expect(result).to have_attributes(status: 204, error: nil)
    expect(result).to be_success
  end

  it "treats redirects and errors as failures without following them" do
    stub_request(:post, url).to_return(status: 302, headers: { "Location" => "http://127.0.0.1/" })
    expect(sender.post(url, "{}", {})).to have_attributes(status: 302, success?: false)

    stub_request(:post, url).to_return(status: 500, body: "x" * 5000)
    result = sender.post(url, "{}", {})
    expect(result.body.bytesize).to eq(1024)
  end

  it "reports timeouts and refused URLs as errors" do
    stub_request(:post, url).to_timeout
    expect(sender.post(url, "{}", {})).to have_attributes(status: nil, success?: false, error: /Timeout|execution expired/)

    internal = described_class.new(resolver: ->(_) { ["10.0.0.1"] })
    expect(internal.post(url, "{}", {}).error).to include("non-public")
  end
end
