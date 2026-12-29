# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::UrlGuard do
  def resolver(*ips) = ->(_host) { ips }

  it "accepts https URLs only, unless http is allowed" do
    expect(described_class.parse!("https://shop.example/hooks").host).to eq("shop.example")
    expect { described_class.parse!("http://shop.example/hooks") }.to raise_error(described_class::Rejected, /scheme/)
    expect(described_class.parse!("http://shop.example/hooks", allow_http: true).scheme).to eq("http")
    expect { described_class.parse!("https://user:pw@shop.example/") }.to raise_error(described_class::Rejected, /credentials/)
    expect { described_class.parse!("ftp://shop.example/") }.to raise_error(described_class::Rejected)
  end

  it "refuses hosts that resolve to internal addresses" do
    uri = described_class.parse!("https://shop.example/hooks")
    %w[127.0.0.1 10.1.2.3 172.20.0.5 192.168.1.1 169.254.169.254 ::1 fd00::1 ::ffff:127.0.0.1
       ::127.0.0.1 64:ff9b::a9fe:a9fe 2002:7f00:1:: 2001:0:7f00:1::].each do |ip|
      expect { described_class.resolve!(uri, resolver: resolver("93.184.216.34", ip)) }
        .to raise_error(described_class::Rejected, /non-public/), ip
    end
    ["93.184.216.34", "2606:4700::1111"].each do |ip|
      expect(described_class.resolve!(uri, resolver: resolver(ip))).to eq(ip)
    end
    expect(described_class.resolve!(uri, allow_private: true, resolver: resolver("127.0.0.1"))).to eq("127.0.0.1")
  end

  it "refuses hosts that do not resolve" do
    uri = described_class.parse!("https://nowhere.invalid/")
    expect { described_class.resolve!(uri, resolver: resolver) }.to raise_error(described_class::Rejected, /does not resolve/)
  end
end
