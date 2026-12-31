#!/usr/bin/env ruby
# frozen_string_literal: true

# Core in which payments that share a transaction always fail, as after a bad release. For drill.rb only.
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core/server"
require "jwallet/telemetry/database"

Payments::PaymentGroup.define_singleton_method(:pay) { |*, **| raise NoMethodError, "a bug put in on purpose" }
Jwallet::Telemetry.setup("core")
Jwallet::Core::Server.new.start
