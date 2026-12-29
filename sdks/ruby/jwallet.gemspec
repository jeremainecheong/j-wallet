# frozen_string_literal: true

require_relative "lib/jwallet/version"

Gem::Specification.new do |spec|
  spec.name = "jwallet"
  spec.version = JWallet::VERSION
  spec.summary = "J-Wallet API client: orders, refunds, payouts, disputes and signed webhooks"
  spec.authors = ["Jeremaine Cheong"]
  spec.required_ruby_version = ">= 3.2"
  spec.files = Dir["lib/**/*.rb", "README.md", base: __dir__]
  spec.require_paths = ["lib"]
  # Not published yet: pushing to any host is refused.
  spec.metadata = { "allowed_push_host" => "https://localhost.invalid", "rubygems_mfa_required" => "true" }
end
