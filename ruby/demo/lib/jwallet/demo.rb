# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../../../core/lib", __dir__)) # core is not a gem; the demo runs its code in process
require "jwallet/core"
require "jwallet/webhook_dispatcher"

module Jwallet
  # The demo world: invented shops and people with six months of history and
  # activity while someone watches. Never part of a real deployment (see Guard).
  module Demo
    # On the public internet, where visitors share one world: edge_api refuses
    # what would spoil it (SharedDemo there), and it starts over by itself.
    def self.shared? = ENV["JWALLET_SHARED_DEMO"] == "1"
  end
end

%w[guard catalog places habits rota script timeline fake_stripe world banking linking saving subscribing paying_out prepaying
   actions shop_front subscription shelf crew counter counter_days takeaway staff customer bank_money bills gifting
   settlement after_sale splits support_desk pots passes status_history paydays finale builder backdate wipe sealed_record
   stripe_post coming_back post_room help_questions books reporting live door engine schedules watch trouble token_bucket
   follow trip trips chase chases
   burst/people burst/pace burst/plan burst/proof burst/watcher burst bursts visitor app].each do |file|
  require_relative "demo/#{file}"
end
