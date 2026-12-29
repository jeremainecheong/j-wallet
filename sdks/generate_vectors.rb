# frozen_string_literal: true

# Writes testdata/webhook_signatures.json with the code that signs real
# webhooks, so every client library is tested against the sender itself.
# Run: ruby sdks/generate_vectors.rb
require "json"
require_relative "../ruby/webhook_dispatcher/lib/jwallet/webhook_dispatcher/signature"

signature = Jwallet::WebhookDispatcher::Signature
secret = "whsec_test_4f1c"
now = 1_798_531_200
body = JSON.generate(id: "0d4c1f5e-7a52-4a0e-9b0b-3f1f0a4f6c11", object: "event", type: "order.completed", schema_version: 1,
                     created: now, data: { order: { id: "7f1c0c1e", merchant_reference: "caf\u00e9 \u2615 no. 7" } })
good = signature.header(body, secret, timestamp: now)
other = signature.compute(body, "whsec_other", now)

cases = [
  ["a valid signature", body, good, now, true],
  ["at the edge of the tolerance", body, good, now + 300, true],
  ["one second too old", body, good, now + 301, false],
  ["too far in the future", body, good, now - 301, false],
  ["any one of several v1 signatures", body, "t=#{now},v1=#{other},#{good.split(',').last}", now, true],
  ["unknown schemes are ignored", body, "#{good},v0=abc", now, true],
  ["a changed body", body.sub("7f1c0c1e", "7f1c0c1f"), good, now, false],
  ["another secret", body, "t=#{now},v1=#{other}", now, false],
  ["a changed timestamp", body, good.sub("t=#{now}", "t=#{now + 1}"), now, false],
  ["no v1 signature", body, "t=#{now}", now, false],
  ["no timestamp", body, good.split(",").last, now, false],
  ["a timestamp that is not a number", body, "t=soon,v1=#{other}", now, false],
  ["a non-ASCII signature", body, "t=#{now},v1=\u00e9", now, false],
  ["an empty header", body, "", now, false]
]
File.write(File.join(__dir__, "testdata/webhook_signatures.json"), "#{JSON.pretty_generate(
  secret:, cases: cases.map { |name, text, header, at, valid| { name:, body: text, header:, now: at, valid: } }
)}\n")
