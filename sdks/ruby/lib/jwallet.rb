# frozen_string_literal: true

require_relative "jwallet/version"
require_relative "jwallet/errors"
require_relative "jwallet/events"
require_relative "jwallet/resource"
require_relative "jwallet/http_client"
require_relative "jwallet/services"
require_relative "jwallet/webhook"
require_relative "jwallet/client"

# The J-Wallet API.
#
#   jwallet = JWallet::Client.new                 # reads JWALLET_API_KEY
#   order = jwallet.orders.create(amount: 4200, currency: "usd")
#   order.checkout_url
module JWallet
end
