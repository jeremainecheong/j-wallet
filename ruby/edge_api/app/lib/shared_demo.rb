# frozen_string_literal: true

# A demo on the public internet: everyone is let in as the same three invented
# people (ruby/demo), so nobody may change what the next visitor finds. With
# JWALLET_SHARED_DEMO=1 only the writes listed here work. They move invented
# money, which the demo keeps topped up and starts afresh each night.
#
# Everything else is refused, including what is added later: new accounts and
# sign-in codes (so no visitor's own email address is ever stored), names, team
# members, keys, webhook addresses, plans, cards, disputes and other people's
# sessions.
#
# Words a visitor types would greet the next one, so orders, refunds
# and payment links get fixed ones, and none may send its buyer to another site.
# Amounts typed at the till go without a name, and its items stay as they are.
# What a visitor may do with invoices: SharedDemo::Invoices.
# A visitor's payment link cannot be edited, and neither can the shops' own.
# An address is words too, so money can only be asked from people the buyer
# already deals with, and nobody can be blocked for the visitors who come after.
module SharedDemo
  MESSAGE = "This is switched off in the shared demo, so everyone finds it the way you did."
  TOO_MUCH = "That is a lot for one visitor. Look around, and try again in a while."
  TOO_BIG = "The shared demo stops at 500 at a time, so one visitor cannot turn a coffee shop into a bank."
  MAX_AMOUNT = 500_00
  REFERENCE = "A visitor's order"
  NOTE = "A visitor's request"
  STRANGERS = "In the shared demo you can only ask people Ines already splits bills with, like Maya, Theo or Priya."
  LINK_TITLE = "A visitor's payment link"
  GIFT_WORDS = { from_name: "A visitor", message: "Something nice is on me." }.freeze
  REASON = "Refunded by a visitor"

  # GraphQL mutations, and whether each one moves money.
  # Pots can be filled and emptied, but not opened or named: a name is words too.
  # Linking banks, automatic top-ups and planned payments stay out: they would outlive the visitor in a wallet everyone shares.
  MUTATIONS = { "VerifySignIn" => nil, "SignOut" => nil, "ApproveOrder" => :demo_moves, "SendMoney" => :demo_moves,
                "AddTestFunds" => :demo_moves, "TopUpWallet" => :demo_moves, "RequestMoney" => :demo_moves,
                "PayMoneyRequest" => :demo_moves, "DeclineMoneyRequest" => :demo_moves, "RemindMoneyRequest" => :demo_moves,
                "CloseMoneyRequests" => :demo_moves,
                "OpenPaymentLinkOrder" => :demo_moves, "OpenTillOrder" => :demo_moves, "PayAsGuest" => :demo_moves,
                "PayWithPrepaid" => :demo_moves,
                "ClaimReward" => nil,
                "PlaceStoreOrder" => :demo_moves, "CancelStoreOrder" => :demo_refunds,
                "OpenInvoiceOrder" => :demo_moves, "AcceptQuote" => :demo_moves, "DeclineQuote" => :demo_moves,
                "TopUpFromBank" => :demo_moves, "ApplyCode" => :demo_moves, "RemoveCode" => :demo_moves, "BuyDeal" => :demo_moves,
                "BuyGiftCard" => :demo_moves, "ClaimGiftCard" => :demo_moves, "RemoveGiftCards" => :demo_moves,
                "MovePotMoney" => :demo_moves, "MoveRoundUps" => :demo_moves, "UseSubscription" => :demo_moves,
                "SwitchSubscription" => :demo_moves }.freeze
  # controller#action of the REST and dashboard endpoints.
  ACTIONS = { "v1/orders#create" => :demo_moves, "v1/orders#confirm" => :demo_moves, "v1/orders#capture" => :demo_moves,
              "v1/orders#void" => :demo_refunds, "v1/refunds#create" => :demo_refunds,
              "v1/payment_links#create" => :demo_moves, "v1/invoices#create" => :demo_moves,
              "v1/invoices#update" => nil, "v1/invoices#discard" => nil, # a draft saves itself while it is written
              "v1/invoices#deliver" => :demo_moves, "v1/invoices#cancel" => :demo_moves,
              "v1/webhook_endpoints#resend" => :demo_moves,
              "v1/webhook_endpoints#test" => :demo_moves,
              "till/sales#create" => :demo_moves, "till/sales#cancel" => :demo_moves,
              "till/refunds#create" => :demo_refunds, "till/passes#undo" => :demo_moves,
              "till/closings#create" => :demo_moves, "till/people#create" => :demo_moves, "till/people#destroy" => nil,
              "till/people#clock" => :demo_moves,
              "till/orders#stage" => :demo_moves, "till/orders#cancel" => :demo_refunds,
              "app/billing#sync" => :demo_moves, "app/payouts#create" => :demo_moves,
              "app/pushes#status" => nil, "app/sessions#destroy" => nil }.freeze

  module_function

  def on? = ENV["JWALLET_SHARED_DEMO"] == "1"

  # Why this visitor may not do it: [code, message], or nil when they may.
  # amount: what they asked to move, in minor units, if they said.
  def refusal(allowed, name, address, amount: nil)
    return unless on?
    return ["shared_demo", MESSAGE] unless allowed.key?(name)
    return ["shared_demo", TOO_BIG] if amount.to_i > MAX_AMOUNT

    limit = allowed[name]
    ["rate_limit", TOO_MUCH] unless limit.nil? || AddressLimits.allow?(limit, address)
  end

  # For the REST controllers.
  module Controller
    extend ActiveSupport::Concern

    included { before_action :keep_shared_demo! }

    private

    def keep_shared_demo!
      return if request.get? || request.head?

      name = "#{controller_path}##{action_name}"
      # DELETE /app/session ends the visitor's own session; with an id it would end somebody else's.
      name = "another session" if name == "app/sessions#destroy" && params[:id]
      code, message = SharedDemo.refusal(ACTIONS, name, CallerAddress.of(request), amount: params[:amount])
      return unless code

      status, type = code == "rate_limit" ? [429, "rate_limit_error"] : [403, "permission_error"]
      raise api_error(status, type, code, message)
    end
  end
end
