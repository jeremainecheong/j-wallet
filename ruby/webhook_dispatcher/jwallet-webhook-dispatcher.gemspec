# frozen_string_literal: true

# The dispatcher's library (endpoints, fan-out, delivery, resend) as a gem, so
# core can serve endpoint management over gRPC with the same code. Karafka is
# only needed by the consumer process and stays in the Gemfile.
Gem::Specification.new do |spec|
  spec.name = "jwallet-webhook-dispatcher"
  spec.version = "0.1.0"
  spec.summary = "Merchant webhook endpoints, delivery and resend for J-Wallet"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb"]
  spec.required_ruby_version = ">= 4.0"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.add_dependency "jwallet-shared"
  spec.add_dependency "jwallet-telemetry"
  spec.add_dependency "pg", "~> 1.7"
  spec.add_dependency "sequel", "~> 5.111"
end
