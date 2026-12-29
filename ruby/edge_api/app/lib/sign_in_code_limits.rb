# frozen_string_literal: true

require "openssl"

# How many different people one network, or one browser on it, may have
# sign-in codes mailed to.
#
# A cafe's guests share its Wi-Fi, and at lunch many join at once. They type
# their code back a moment later; strangers somebody writes to never do. So
# what is kept low is the number of addresses still unanswered, and signing in
# takes that person off the count. It clears no other name, so using mailboxes
# of one's own buys nothing. ALL bounds even those.
#
# One browser gets few, so that somebody misusing the Wi-Fi is stopped before
# the network is. Asking again for the same address counts once here: core
# limits codes per address, and guesses per code.
#
# Emails are kept only as keyed hashes. If Redis is down nothing is counted.
module SignInCodeLimits
  Limit = Data.define(:name, :most, :period, :whose, :unanswered)
  LIMITS = [
    Limit.new(name: "browser", most: 8, period: 15.minutes, whose: :device, unanswered: true),
    Limit.new(name: "network", most: 30, period: 15.minutes, whose: :address, unanswered: true),
    Limit.new(name: "network-day", most: 150, period: 1.day, whose: :address, unanswered: true),
    Limit.new(name: "all", most: 120, period: 15.minutes, whose: :address, unanswered: false)
  ].freeze

  module_function

  # Before a code is mailed. False when too many others were mailed from here.
  def allow?(email, address:, device: nil)
    who = { address: CallerAddress.group(address), device: }
    now = Time.current.to_i
    counted = []
    LIMITS.each do |limit|
      next if who[limit.whose].nil? || !note(limit, email, who, now)

      counted << limit
      next if count(limit, who, now) <= limit.most * AddressLimits.multiplier

      # Nothing is mailed, so nothing stays counted.
      counted.each { take_back(it, email, who) }
      return false
    end
    true
  end

  # They typed the code back, so it was their own address.
  def answered(email, address:, device: nil)
    who = { address: CallerAddress.group(address), device: }
    LIMITS.each { take_back(it, email, who) if it.unanswered && who[it.whose] }
  end

  # Remembers that this address was mailed, and in which period. False if it already was.
  def note(limit, email, who, now)
    Rails.cache.write(mailed_key(limit, email, who), now / limit.period.to_i, unless_exist: true, expires_in: limit.period)
  end

  def count(limit, who, now)
    Rails.cache.increment(count_key(limit, who, now / limit.period.to_i), 1, expires_in: limit.period * 2).to_i
  end

  # From the period it was counted in. Only whoever deletes the note takes it back, so it happens once.
  def take_back(limit, email, who)
    key = mailed_key(limit, email, who)
    period = Rails.cache.read(key) or return
    return unless Rails.cache.delete(key)

    Rails.cache.decrement(count_key(limit, who, period), 1, expires_in: limit.period * 2)
  end

  def count_key(limit, who, period) = "sign-in-codes:#{limit.name}:#{who[limit.whose]}:#{period}"

  def mailed_key(limit, email, who)
    secret = Rails.application.key_generator.generate_key("sign-in code limits: email", 32)
    "sign-in-codes:#{limit.name}:#{who[limit.whose]}:to:#{OpenSSL::HMAC.hexdigest('SHA256', secret, email.strip.downcase)}"
  end

  private_class_method :note, :count, :take_back, :count_key, :mailed_key
end
