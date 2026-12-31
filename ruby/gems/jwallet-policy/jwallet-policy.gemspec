# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "jwallet-policy"
  spec.version = "0.1.0"
  spec.summary = "Who may do what in J-Wallet: the rules, in Cedar, and how Ruby services ask them"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb", "rules/*"]
  spec.required_ruby_version = ">= 4.0"
  # Before 1.0, a minor version may change how it is called.
  spec.add_dependency "cedar_policy", "~> 0.14.0"
  spec.metadata["rubygems_mfa_required"] = "true"
end
