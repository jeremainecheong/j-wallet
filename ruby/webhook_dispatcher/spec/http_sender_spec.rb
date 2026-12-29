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

  # A real socket: WebMock hands over the whole answer at once.
  def answering
    WebMock.allow_net_connect!
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      client = server.accept
      client.readpartial(4096)
      yield client
    rescue SystemCallError, IOError
      nil # the sender hung up, which is the point
    end
    local = described_class.new(allow_http: true, allow_private_hosts: true, max_seconds: 0.5)
    local.post("http://127.0.0.1:#{server.addr[1]}/hooks", "{}", {})
  ensure
    thread&.kill
    server&.close
    WebMock.disable_net_connect!
  end

  it "stops reading an endless answer" do
    result = answering do |client|
      client.write("HTTP/1.1 200 OK\r\n\r\n")
      loop { client.write("x" * 4096) }
    end
    expect(result).to have_attributes(status: 200, body: "x" * 1024, error: nil)
  end

  it "gives up on an answer that trickles in" do
    result = answering do |client|
      client.write("HTTP/1.1 200 OK\r\n")
      loop { client.write("X-Slow: 1\r\n") && sleep(0.05) }
    end
    expect(result).to have_attributes(status: nil, error: /no complete answer/)
    expect(result.duration_ms).to be < 2000
  end

  it "reports timeouts and refused URLs as errors" do
    stub_request(:post, url).to_timeout
    expect(sender.post(url, "{}", {})).to have_attributes(status: nil, success?: false, error: /Timeout|execution expired/)

    internal = described_class.new(resolver: ->(_) { ["10.0.0.1"] })
    expect(internal.post(url, "{}", {}).error).to include("non-public")
  end
end
