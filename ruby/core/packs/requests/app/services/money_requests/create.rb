# frozen_string_literal: true

require "securerandom"

module MoneyRequests
  # Makes an ask and its requests, after checking that they add up, that the
  # asker may ask, and that nobody is being pestered.
  class Create
    OPERATION = "money_requests.create"
    MAX_NOTE = 80
    # Notes are mailed to people who may not know the asker, so they cannot
    # carry a link.
    LINK = %r{://|\bwww\.|\b[a-z0-9-]+\.[a-z]{2,}/}i
    # More than anyone could pay at once (Identity::Limits).
    MAX_SHARE = Identity::Limits::TABLE.fetch("VERIFIED").fetch(:max_send)

    # The asker's paid order: the money they paid (a shop's reward may have
    # covered the rest), what came back and what is already asked for.
    ORDER_SQL = <<~SQL
      SELECT o.currency, m.name AS merchant_name,
             (SELECT COALESCE(sum(p.amount - p.reward_amount), 0) FROM payments.payments AS p
               WHERE p.order_id = o.id AND p.status = 'SUCCEEDED')::INT8 AS paid,
             (SELECT COALESCE(sum(r.amount - r.reward_amount), 0) FROM payments.refunds AS r
               WHERE r.order_id = o.id AND r.status IN ('PENDING', 'SUCCEEDED'))::INT8 AS refunded,
             (SELECT COALESCE(sum(q.amount), 0) FROM wallet.asks AS k JOIN wallet.money_requests AS q ON q.ask_id = k.id
               WHERE k.order_id = o.id AND k.requester_id = :requester_id
                 AND (q.status IN ('PAID', 'SETTLED') OR (q.status = 'OPEN' AND q.expires_at > now())))::INT8 AS asked
        FROM orders.orders AS o JOIN onboarding.merchants AS m ON m.id = o.merchant_id
       WHERE o.id = :order_id
         AND EXISTS (SELECT 1 FROM payments.payments AS p
                       LEFT JOIN payments.payment_attempts AS a ON a.id = p.payment_attempt_id
                       LEFT JOIN wallet.wallets AS w ON w.id = p.wallet_id
                      WHERE p.order_id = o.id AND p.status = 'SUCCEEDED'
                        AND :requester_id IN (a.buyer_id, w.owner_id))
    SQL

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, requester_id:, total:, shares:, own_share:, note:, order_id:)
      email = BuyerAccounts.find!(@db, requester_id).fetch("email")
      ask = { requester_id:, currency: total.currency, total: total.amount_minor, own_share:, note: note!(note),
              order_id: order_id.to_s.empty? ? nil : order_id }
      shares = shares!(shares, email)
      adds_up!(ask, shares)
      Wallet.open(@db, owner_id: requester_id, currency: total.currency) # where the money will arrive
      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { **ask, shares: shares.map(&:to_a) }) do
          may_ask!(requester_id, shares)
          { "ask_id" => write(ask, shares) }
        end
      end.fetch("ask_id")
    end

    private

    def note!(note)
      note = note.to_s.gsub(/[[:cntrl:]\s]+/, " ").strip
      raise InvalidRequest, "Keep the note under #{MAX_NOTE} characters" if note.length > MAX_NOTE
      raise InvalidRequest, "Notes cannot contain links" if LINK.match?(note)

      note
    end

    def shares!(shares, own_email)
      raise InvalidRequest, "Choose at least one person" if shares.empty?
      raise InvalidRequest, "Ask at most #{MAX_PEOPLE} people at a time" if shares.size > MAX_PEOPLE

      shares = shares.map { |share| share.merge(email: address!(share.fetch(:email))) }
      raise InvalidRequest, "You cannot ask yourself for money" if shares.any? { |s| s[:email] == own_email }
      raise InvalidRequest, "Each person can be asked once per bill" if shares.uniq { |s| s[:email] }.size < shares.size

      shares.each { |share| amount!(share[:amount_minor]) }
    end

    def address!(email)
      BuyerAccounts.normalize_email(email)
    rescue BuyerAccounts::InvalidRequest
      raise InvalidRequest, "#{email.to_s.strip[0, 80]} is not an email address"
    end

    def amount!(minor)
      raise InvalidRequest, "Each share must be more than zero" unless minor.positive?
      raise InvalidRequest, "That is more than anyone can send at once" if minor > MAX_SHARE
    end

    def adds_up!(ask, shares)
      raise InvalidRequest, "Your own share cannot be negative" if ask[:own_share].negative?
      return if ask[:own_share] + shares.sum { |s| s[:amount_minor] } == ask[:total]

      raise InvalidRequest, "The shares do not add up to the total"
    end

    # Everyone asked sees who is asking, so the asker has said who they are.
    def may_ask!(requester_id, shares)
      policy = Identity.policy(@db, requester_id)
      if policy.restricted?("send_money")
        raise Identity::LimitExceeded.new("buyer_restricted", "J-Wallet has paused asking for money on this account")
      end
      unless policy.can_send?
        raise Identity::LimitExceeded.new("verification_required",
                                          "Add your name and country to your profile before asking for money")
      end

      not_too_many!(requester_id, shares)
    end

    # Under SERIALIZABLE two asks at once cannot both slip under a limit.
    def not_too_many!(requester_id, shares)
      today = @db[REQUESTS].where(requester_id:).where(Sequel.lit("created_at > now() - INTERVAL '24 hours'")).count
      raise TooMany, "You have asked a lot of people today. Try again tomorrow." if today + shares.size > MAX_PER_DAY

      waiting = @db[REQUESTS].where(requester_id:, payer_email: shares.map { |s| s[:email] }, status: "OPEN")
                             .where(Sequel.lit("expires_at > now()")).group_and_count(:payer_email)
                             .having(Sequel.lit("count(*) >= ?", MAX_OPEN_PER_PERSON)).first
      return unless waiting

      raise TooMany, "#{waiting[:payer_email]} already has #{MAX_OPEN_PER_PERSON} requests from you waiting"
    end

    def write(ask, shares)
      id = SecureRandom.uuid
      @db[ASKS].insert(id:, **ask, merchant_name: ask[:order_id] && shop!(ask))
      rows = shares.map do |share|
        { id: SecureRandom.uuid, ask_id: id, requester_id: ask[:requester_id], payer_email: share[:email],
          amount: share[:amount_minor], currency: ask[:currency],
          expires_at: Sequel.lit("now() + ?::INTERVAL", "#{EXPIRE_DAYS} days") }
      end
      @db[REQUESTS].multi_insert(rows)
      rows.each { |row| MoneyRequests.publish(@db, "wallet.request.created", row) }
      id
    end

    # The shop's name, once the payment is known to be the asker's and to
    # cover what they ask for on top of earlier splits of it.
    def shop!(ask)
      raise InvalidRequest, "That payment is not one of yours" unless Jwallet::Shared::Ids.uuid?(ask[:order_id])

      order = @db.fetch(ORDER_SQL, order_id: ask[:order_id], requester_id: ask[:requester_id]).first or
        raise InvalidRequest, "Only a payment you made can be split"
      asking = ask[:total] - ask[:own_share]
      if order[:currency] != ask[:currency] || asking > order[:paid] - order[:refunded] - order[:asked]
        raise InvalidRequest, "That is more than is left to split of this payment"
      end

      order[:merchant_name]
    end
  end
end
