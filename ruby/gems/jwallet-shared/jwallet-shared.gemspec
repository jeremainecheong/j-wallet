# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "jwallet-shared"
  spec.version = "0.1.0"
  spec.summary = "Shared database (Sequel), money and outbox helpers for J-Wallet Ruby services"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb", "events/**/*.json"]
  spec.required_ruby_version = ">= 4.0"
  spec.add_dependency "pg", "~> 1.7"
  spec.add_dependency "sequel", "~> 5.111"
  spec.metadata["rubygems_mfa_required"] = "true"
end
