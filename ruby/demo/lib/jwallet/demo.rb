# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../../../core/lib", __dir__)) # core is not a gem; the demo runs its code in process
require "jwallet/core"
require "jwallet/webhook_dispatcher"

module Jwallet
  # The demo world: invented shops and people with six months of history and
  # activity while someone watches. Never part of a real deployment (see Guard).
  module Demo
  end
end

%w[guard catalog script timeline fake_stripe world actions shop_front subscription customer settlement after_sale splits finale
   builder backdate wipe
   post_room books live door engine schedules app].each do |file|
  require_relative "demo/#{file}"
end
