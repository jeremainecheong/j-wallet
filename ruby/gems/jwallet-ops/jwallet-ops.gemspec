# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "jwallet-ops"
  spec.version = "0.1.0"
  spec.summary = "Read-only ops console queries and GraphQL schema for J-Wallet, mounted in edge_api"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb"]
  spec.required_ruby_version = ">= 4.0"
  spec.metadata["rubygems_mfa_required"] = "true"
  spec.add_dependency "graphql", "~> 2.5"
  spec.add_dependency "jwallet-policy"
  spec.add_dependency "jwallet-shared"
  spec.add_dependency "pg", "~> 1.7"
  spec.add_dependency "rack", "~> 3.1"
  spec.add_dependency "sequel", "~> 5.111"
end
