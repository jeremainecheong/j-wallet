# frozen_string_literal: true

module Wallet
  # Enforces the buyer's KYC limits (Identity::Limits) where money would enter
  # or leave a wallet. Each check runs inside the transaction that moves the
  # money, after the wallets are locked, and raises Identity::LimitExceeded.
  #
  # Window sums read the wallet's own transfers and top-ups. Under
  # SERIALIZABLE, two requests that both read a window and then write into it
  # conflict, so one retries and sees the other's amount: limits hold under
  # concurrency without extra locks.
  #
  # Not limited: paying merchants (money leaves to a verified merchant),
  # refunds and dispute reversals (money returning to the buyer), sandbox test
  # funding, and a top-up being credited once the card was charged (the limit
  # was checked when the top-up started, counting other pending top-ups).
  module Limits
    TOPUPS = Sequel[:wallet][:topups]
    POTS = Sequel[:wallet][:pots]
    # Window limit => [error code, verb for the message].
    WINDOWS = { send_window: %w[send_limit_exceeded send], topup_window: ["topup_limit_exceeded", "top up"] }.freeze

    module_function

    # A P2P transfer: the sender's send limits and the recipient's balance cap.
    def check_transfer!(db, from, to, amount)
      policies = Identity.policies(db, [from[:owner_id], to[:owner_id]])
      sender = policies.fetch(from[:owner_id])
      restricted!(sender, "send_money", "sending money")
      unless sender.can_send?
        raise Identity::LimitExceeded.new("verification_required",
                                          "Add your name and country to your profile before sending money")
      end
      if amount.amount_minor > sender.max_send
        raise Identity::LimitExceeded.new("send_limit_exceeded",
                                          "#{sender.tier} buyers may send at most #{money(sender.max_send, amount)} at a time")
      end
      window!(sender, :send_window, sent(db, from[:id]), amount) if sender.send_window
      settled!(db, from, amount)
      recipient = policies.fetch(to[:owner_id])
      balance!(db, to, amount, recipient, "recipient_balance_limit_exceeded") do
        "The recipient's wallet cannot hold more money until they verify their identity"
      end
    end

    # Money about to be set aside in a savings pot. The same rule as for
    # sending: a pot must not shelter money from a debt or a bounced top-up.
    def check_set_aside!(db, wallet, amount)
      settled!(db, wallet, amount, doing: "saving money") do |held, left|
        "#{held} of your balance is from a bank top-up still on its way. You can save up to #{left} now"
      end
    end

    # What of the balance is the owner's to send or set aside, in minor units.
    def free(db, wallet)
      held, owed = held_and_owed(db, wallet[:id])
      owed.positive? ? 0 : [Ledger.balance(db, wallet[:ledger_account_id]) - held, 0].max
    end

    # Money given ahead of a bank top-up may be spent in shops but not sent on:
    # once it has reached somebody else there is no taking it back. And a
    # wallet that owes money pays that first.
    def settled!(db, wallet, amount, doing: "sending money")
      held, owed = held_and_owed(db, wallet[:id])
      if owed.positive?
        raise Identity::LimitExceeded.new("money_owed", "Pay back the #{money(owed, amount)} you owe before #{doing}")
      end
      return if held.zero?

      left = [Ledger.balance(db, wallet[:ledger_account_id]) - held, 0].max
      return if amount.amount_minor <= left

      held, left = [held, left].map { |minor| money(minor, amount) }
      message = yield(held, left) if block_given?
      message ||= "#{held} of your balance is from a bank top-up still on its way. " \
                  "You can pay shops with it now, and send up to #{left} to people"
      raise Identity::LimitExceeded.new("funds_not_cleared", message)
    end

    def held_and_owed(db, wallet_id)
      held = db[TOPUPS].where(wallet_id:, status: "PENDING").select(Sequel.function(:sum, :advanced))
      owed = db[Owed::DEBTS].where(wallet_id:).select(:amount)
      db.select(held.as(:held), owed.as(:owed)).first.values_at(:held, :owed).map(&:to_i)
    end

    # A top-up about to start: top-up volume and balance cap, both
    # counting top-ups that are still pending.
    def check_topup!(db, wallet, amount)
      policy = Identity.policy(db, wallet[:owner_id])
      restricted!(policy, "top_up", "topping up")
      pending, window = topups(db, wallet[:id])
      window!(policy, :topup_window, window, amount)
      balance!(db, wallet, amount + pending_money(pending, amount), policy, "balance_limit_exceeded") do
        "#{policy.tier} wallets may hold at most #{money(policy.max_balance, amount)}, counting pending top-ups"
      end
    end

    def restricted!(policy, product, doing)
      return unless policy.restricted?(product)

      raise Identity::LimitExceeded.new("buyer_restricted", "J-Wallet has paused #{doing} on this account")
    end

    def window!(policy, name, used, amount)
      limit = policy.public_send(name)
      return if limit.nil? || used + amount.amount_minor <= limit

      code, verb = WINDOWS.fetch(name)
      left = [limit - used, 0].max
      raise Identity::LimitExceeded.new(code, "#{policy.tier} buyers may #{verb} #{money(limit, amount)} per " \
                                              "#{Identity::Limits::WINDOW_DAYS} days; #{money(left, amount)} is left")
    end

    def balance!(db, wallet, incoming, policy, code)
      return if policy.max_balance.nil?
      return if holdings(db, wallet) + incoming.amount_minor <= policy.max_balance

      raise Identity::LimitExceeded.new(code, yield)
    end

    # The balance and what is set aside in savings pots: both are stored value.
    def holdings(db, wallet)
      pots = db[POTS].where(wallet_id: wallet[:id], status: "OPEN").select_map(:ledger_account_id)
      Ledger.balances(db, [wallet[:ledger_account_id], *pots]).values.sum
    end

    def sent(db, wallet_id)
      db[TRANSFERS].where(from_wallet_id: wallet_id).where(Sequel[:created_at] > window_start).sum(:amount).to_i
    end

    # [still to come, window total] of the wallet's top-ups that were not
    # refused. What a bank top-up gave ahead is in the balance already.
    def topups(db, wallet_id)
      pending = Sequel.function(:sum, Sequel.case({ { status: "PENDING" } => Sequel[:amount] - :advanced }, 0)).as(:pending)
      row = db[TOPUPS].where(wallet_id:, status: %w[PENDING SUCCEEDED]).where(Sequel[:created_at] > window_start)
                      .select(pending, Sequel.function(:sum, :amount).as(:total)).first
      [row[:pending].to_i, row[:total].to_i]
    end

    def window_start = Sequel.lit("now() - ?::INTERVAL", "#{Identity::Limits::WINDOW_DAYS} days")
    def pending_money(minor, like) = like.with(amount_minor: minor)
    def money(minor, like) = like.with(amount_minor: minor).to_s
  end
end
