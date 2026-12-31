# frozen_string_literal: true

# The mailer's library (queue, templates, preferences) as a gem, so core can
# queue an email in its own transaction. Karafka and the mail gem are only
# needed by the mailer's processes and stay in the Gemfile.
Gem::Specification.new do |spec|
  spec.name = "jwallet-mailer"
  spec.version = "0.1.0"
  spec.summary = "Email queue, templates and preferences for J-Wallet"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb"]
  spec.required_ruby_version = ">= 4.0"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.add_dependency "jwallet-policy"
  spec.add_dependency "jwallet-shared"
  spec.add_dependency "pg", "~> 1.7"
  spec.add_dependency "sequel", "~> 5.111"
end
