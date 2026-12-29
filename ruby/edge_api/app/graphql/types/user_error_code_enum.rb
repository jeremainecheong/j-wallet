# frozen_string_literal: true

module Types
  # Codes for expected refusals in mutation payloads.
  class UserErrorCodeEnum < BaseEnum
    graphql_name "UserErrorCode"

    value "PASSKEY_EXPIRED", "The passkey answer came too late or was used before: start again"
    value "PASSKEY_REFUSED", "The passkey is not known here or did not check out: use an emailed code"
    value "TOO_MANY", "The account holds as many of these as it can"
    value "INSUFFICIENT_FUNDS", "The wallet balance does not cover the amount"
    value "NOT_PAYABLE", "The order or request is already paid, cancelled or not payable this way"
    value "SOLD_OUT", "There is not enough left, or it is not sold any more"
    value "TIME_GONE", "The pickup time is not on offer any more; choose another"
    value "NOT_FOUND", "No such order or request, or no account with the recipient's email"
    value "INVALID", "The request was malformed, or the idempotency key was reused for another request"
    value "NOT_ALLOWED", "This server does not allow the action"
    value "VERIFICATION_REQUIRED", "The buyer must verify (add a profile or an identity document) first"
    value "LIMIT_EXCEEDED", "The amount is over a wallet limit for the buyer's tier, or the product is paused"
    value "CODE_INVALID", "The sign-in code is wrong; the buyer may try again"
    value "CODE_EXPIRED", "The sign-in code is used, expired or out of guesses; request a new one"
    value "CARD_DECLINED", "The card issuer or Stripe refused the card"
    value "REWARD_CHANGED", "The reward the buyer was shown is no longer there; read orderReward again"
    value "CODE_REFUSED", "The code cannot be used on this order; message says why"
    value "CODE_GONE", "The order's discount code stopped working and was taken off: order has the new price"
    value "PRICE_CHANGED", "It no longer costs what the buyer was shown. On an order, order has the new price"
    value "PREPAID_CHANGED", "A gift card or deal on the order was spent elsewhere meanwhile: order says what is left to pay"
    value "ALREADY_JOINED", "The buyer has this subscription already"
    value "USED_UP", "Everything the plan includes has been used; read moreAt"
    value "OFFER_CHANGED", "The amount the buyer was shown is not right any more; read subscriptionOffer again"
    value "BANK_ACCOUNT_REFUSED", "The bank account cannot be used; link another one"
    value "FUNDS_NOT_CLEARED", "Part of the balance is from a bank top-up still on its way: for shops, not people"
    value "MONEY_OWED", "The wallet owes money for a top-up that came back; that is paid first"
    value "UNDER_REVIEW", "Somebody is checking this first. Nothing moved; the buyer gets an email when they can try again"
    value "STOPPED", "Refused for the buyer's or the shop's safety. Another way to pay may work"
    value "SIGN_IN_TO_PAY", "Paying by card without an account is not possible here right now: sign in first"
    value "TRY_LATER", "Nothing moved. Try again in a few minutes, with a new idempotency key"
    value "NOT_DELETABLE", "Something must be settled before the account can be deleted; see PersonalData.blockers"
    value "RATE_LIMITED", "Too many requests; wait and try again"
    value "RETRY", "The outcome is unknown; retry with the same idempotency key"
  end
end
