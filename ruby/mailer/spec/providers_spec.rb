# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Mailer::Providers do
  let(:message) { Jwallet::Mailer.render("welcome", {}, id: SecureRandom.uuid, to: "ana@example.com") }

  describe Jwallet::Mailer::Providers::Resend do
    subject(:resend) { described_class.new(api_key: "re_test", clock: -> { Time.utc(2026, 12, 29, 23, 0, 0) }) }

    let(:url) { "https://api.resend.com/emails" }

    def answer(status, name, headers = {}) = stub_request(:post, url).to_return(status:, body: JSON.generate(name:), headers:)

    it "sends with the email id as the idempotency key" do
      stub_request(:post, url).to_return(status: 200, body: '{"id":"re_1"}')
      expect(resend.deliver(message)).to eq("re_1")
      expect(WebMock).to(have_requested(:post, url).with(headers: { "Idempotency-Key" => message.id }) do |request|
        JSON.parse(request.body).values_at("to", "subject") == [["ana@example.com"], "Welcome to jwallet"]
      end)
    end

    it "waits out rate limits and quotas" do
      answer(429, "rate_limit_exceeded", "retry-after" => "3")
      expect { resend.deliver(message) }.to raise_error(Jwallet::Mailer::Providers::Deferred) { expect(it.retry_in).to eq(3) }
      answer(429, "daily_quota_exceeded")
      expect { resend.deliver(message) }.to raise_error(Jwallet::Mailer::Providers::Deferred) { expect(it.retry_in).to eq(3660) }
    end

    it "keeps the email while our key is wrong, and drops one that is refused" do
      answer(401, "validation_error")
      expect { resend.deliver(message) }.to raise_error(Jwallet::Mailer::Providers::Deferred)
      answer(422, "validation_error")
      expect { resend.deliver(message) }.to raise_error(Jwallet::Mailer::Providers::Rejected)
    end

    it "treats a key used with an older template as sent" do
      answer(409, "invalid_idempotent_request")
      expect(resend.deliver(message)).to eq("already-accepted")
      answer(409, "concurrent_idempotent_requests")
      expect { resend.deliver(message) }.to raise_error(RuntimeError)
    end

    it "knows a refused connection sent nothing, and a timeout may have" do
      stub_request(:post, url).to_raise(Errno::ECONNREFUSED)
      expect { resend.deliver(message) }.to raise_error(Jwallet::Mailer::Providers::Deferred)
      stub_request(:post, url).to_raise(Net::ReadTimeout)
      expect { resend.deliver(message) }.to raise_error(Net::ReadTimeout)
    end
  end

  describe Jwallet::Mailer::Providers::Smtp do
    it "builds one message with both bodies and a stable id" do
      mail = described_class.new("smtp://localhost:1025").build(message)
      expect(mail.message_id).to eq("#{message.id}@jwallet.example")
      expect(mail.text_part.decoded).to include("Your wallet is open")
      expect(mail.html_part.decoded).to include("<!doctype html>")
    end
  end

  it "refuses an unknown provider" do
    config = Jwallet::Mailer::Config.from_env("MAIL_PROVIDER" => "pigeon")
    expect { described_class.build(config) }.to raise_error(Jwallet::Mailer::ConfigurationError)
  end
end
