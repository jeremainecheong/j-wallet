# frozen_string_literal: true

# A buyer's passkeys, from core.
module Passkeys
  V1 = Jwallet::Core::V1
  DEVICES = { /iPhone/ => "iPhone", /iPad/ => "iPad", /Android/ => "Android device", /Windows/ => "Windows computer",
              /Macintosh/ => "Mac", /CrOS/ => "Chromebook", /Linux/ => "Linux computer" }.freeze

  module_function

  def list(core, buyer_id:, deadline:)
    core.passkeys.list_passkeys(V1::ListPasskeysRequest.new(buyer_id:), deadline:).passkeys.to_a
  end

  # What the buyer would call the device they are holding.
  def device(user_agent) = DEVICES.find { |pattern, _| pattern.match?(user_agent.to_s) }&.last || "This device"
end
