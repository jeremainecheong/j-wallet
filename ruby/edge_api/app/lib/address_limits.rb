# frozen_string_literal: true

# How often one address may do things that need no sign-in. These sit in
# front of the limits core keeps per email and per code, which one address
# trying many emails would never meet.
#
# Checked where the work happens, not once per request: a GraphQL request can
# ask for the same mutation many times under different names.
#
# If Redis is down nothing is counted and requests go through; core's own
# limits still hold.
module AddressLimits
  LIMITS = {
    buyer_api: [1_200, 1.minute],
    # Who may be mailed a code to sign in with is SignInCodeLimits.
    confirmation_code: [10, 15.minutes],
    # Everyone in a shop shares its Wi-Fi's one address. What stops guessing is that core allows few
    # guesses per code and per email, and that few unanswered codes leave one address.
    verify_sign_in: [240, 15.minutes],
    passkey: [240, 15.minutes],
    demo_sign_in: [30, 15.minutes],
    # Paying without an account. A whole cafe may do so from its Wi-Fi's one address, so this only
    # stops floods; core's fraud checks tell somebody trying out stolen cards from the queue.
    guest_payment: [120, 15.minutes],
    payment_link_order: [120, 15.minutes],
    # Each one with an address sends an email.
    claim_reward: [120, 15.minutes],
    # Trying out codes. Everyone in a shop shares its Wi-Fi's one address.
    checkout_code: [120, 15.minutes],
    # Each one with an address may send an email.
    gift_card: [30, 15.minutes],
    invoice: [60, 15.minutes],
    till_order: [600, 15.minutes],
    store_order: [600, 15.minutes],
    # The way out of a shop's messages, open to anyone with the link from one.
    stop_code: [120, 15.minutes],
    team_start_sign_in: [10, 15.minutes],
    team_verify_sign_in: [30, 15.minutes],
    # Each question mails the address that was typed in.
    help_question: [10, 1.hour],
    help_link: [120, 15.minutes],
    api_key_refusals: [60, 5.minutes],
    # One visitor to the shared demo (SharedDemo).
    demo_moves: [60, 1.hour],
    demo_refunds: [6, 1.hour]
  }.freeze

  module_function

  # Counts one use. False once the address is over the limit.
  def allow?(name, address)
    limit, period = LIMITS.fetch(name)
    count = Rails.cache.increment(key(name, address), 1, expires_in: period)
    count.nil? || count <= limit * multiplier
  end

  # Whether the limit is already used up, without counting.
  def spent?(name, address)
    Rails.cache.read(key(name, address), raw: true).to_i >= LIMITS.fetch(name).first * multiplier
  end

  # Load and stress tests come from one address, so their stack raises this.
  def multiplier = Integer(ENV.fetch("ADDRESS_LIMIT_MULTIPLIER", "1"))

  def key(name, address) = "address-limit:#{name}:#{CallerAddress.group(address)}"
end
