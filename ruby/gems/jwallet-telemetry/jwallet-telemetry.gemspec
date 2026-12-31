# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = "jwallet-telemetry"
  spec.version = "0.1.0"
  spec.summary = "Logs, traces, metrics and health checks for J-Wallet Ruby services"
  spec.authors = ["Jeremaine"]
  spec.files = Dir["lib/**/*.rb"]
  spec.required_ruby_version = ">= 4.0"
  spec.add_dependency "logger", "~> 1.7"
  spec.add_dependency "opentelemetry-exporter-otlp", "~> 0.37"
  spec.add_dependency "opentelemetry-sdk", "~> 1.14"
  spec.add_dependency "prometheus-client", "~> 5.0"
  spec.add_dependency "pyroscope", "~> 1.1"
  spec.metadata["rubygems_mfa_required"] = "true"
end
