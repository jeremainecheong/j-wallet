# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "jwallet-proto"
  spec.version = "0.1.0"
  spec.summary = "Generated protobuf messages and gRPC stubs for J-Wallet"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb"]
  spec.required_ruby_version = ">= 4.0"
  spec.add_dependency "google-protobuf", "~> 4.0"
  spec.add_dependency "grpc", "~> 1.86"
  spec.metadata["rubygems_mfa_required"] = "true"
end
