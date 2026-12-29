# frozen_string_literal: true

require "base64"
require "time"

module MoneyRequests
  # Reads. Asks come with everyone's answer, for the asker; requests come as
  # the person asked sees them. Rows are hashes with symbol keys, :status
  # already saying EXPIRED where that is so.
  class View
    ACCOUNTS = Sequel[:identity][:buyer_accounts]
    DEFAULT_LIMIT = 20
    MAX_LIMIT = 50
    # Sorts after every real ask, so the first page starts at the newest.
    NEWEST = ["9999-12-31T00:00:00Z", "ffffffff-ffff-ffff-ffff-ffffffffffff"].freeze

    # known: the viewer has sent this person money before.
    REQUEST_SQL = <<~SQL
      SELECT r.id, r.ask_id, r.requester_id, r.payer_email, r.amount, r.currency, r.status, r.created_at, r.expires_at,
             a.total, a.note, a.merchant_name, b.email AS requester_email, now() AS now,
             EXISTS (SELECT 1 FROM wallet.wallets AS mine
                       JOIN wallet.transfers AS t ON t.from_wallet_id = mine.id
                       JOIN wallet.wallets AS theirs ON theirs.id = t.to_wallet_id
                      WHERE mine.owner_id = :viewer_id AND theirs.owner_id = r.requester_id) AS known
        FROM wallet.money_requests AS r
        JOIN wallet.asks AS a ON a.id = r.ask_id
        JOIN identity.buyer_accounts AS b ON b.buyer_id = r.requester_id
    SQL

    INCOMING_SQL = <<~SQL.freeze
      #{REQUEST_SQL}
       WHERE r.payer_email = :email AND r.status = 'OPEN' AND r.expires_at > now()
         AND NOT EXISTS (SELECT 1 FROM wallet.request_blocks AS x WHERE x.email = r.payer_email AND x.requester_id = r.requester_id)
       ORDER BY r.created_at DESC LIMIT 50
    SQL

    def initialize(db)
      @db = db
    end

    def ask!(ask_id)
      row = Jwallet::Shared::Ids.uuid?(ask_id) && @db[ASKS].where(id: ask_id).first
      row ? with_shares([row]).first : raise(NotFound, "request not found")
    end

    # Returns [asks, next_cursor].
    def asks(requester_id:, limit:, cursor:)
      raise NotFound, "buyer not found" unless Jwallet::Shared::Ids.uuid?(requester_id)

      limit = DEFAULT_LIMIT if limit.zero?
      raise InvalidRequest, "limit must be between 1 and #{MAX_LIMIT}" unless limit.between?(1, MAX_LIMIT)

      at, id = cursor.to_s.empty? ? NEWEST : decode(cursor)
      rows = @db[ASKS].where(requester_id:).where(Sequel.lit("(created_at, id) < (?::TIMESTAMPTZ, ?::UUID)", at, id))
                      .reverse(:created_at, :id).limit(limit + 1).all
      [with_shares(rows.first(limit)), rows.size > limit ? encode(rows[limit - 1]) : nil]
    end

    # Empty for a sandbox guest, whom nobody can ask.
    def incoming(buyer_id)
      email = email_of(buyer_id) or return []
      @db.fetch(INCOMING_SQL, email:, viewer_id: buyer_id).map { |row| request(row, email) }
    end

    def request!(request_id, viewer_id:)
      viewer_id = nil if viewer_id.to_s.empty?
      row = Jwallet::Shared::Ids.uuid?(request_id) &&
            @db.fetch("#{REQUEST_SQL} WHERE r.id = :id", id: request_id, viewer_id:).first
      row ? request(row, viewer_id && email_of(viewer_id)) : raise(NotFound, "request not found")
    end

    def blocked(buyer_id)
      email = email_of(buyer_id) or return []
      @db[BLOCKS.as(:x)].join(ACCOUNTS.as(:b), { buyer_id: Sequel[:x][:requester_id] }).where(Sequel[:x][:email] => email)
                        .order(Sequel[:b][:email]).select(Sequel[:x][:requester_id], Sequel[:b][:email]).all
    end

    private

    def email_of(buyer_id)
      Jwallet::Shared::Ids.uuid?(buyer_id) ? @db[ACCOUNTS].where(buyer_id:).get(:email) : nil
    end

    def with_shares(asks)
      requests = @db[REQUESTS].where(ask_id: asks.map { |a| a[:id] }).select_append(Sequel.function(:now).as(:now))
                              .order(:payer_email).all.group_by { |r| r[:ask_id] }
      asks.map { |ask| ask.merge(shares: requests.fetch(ask[:id], []).map { |r| share(r) }) }
    end

    def share(row) = row.merge(status: MoneyRequests.state(row), remind_from: MoneyRequests.remind_from(row))

    def request(row, viewer_email)
      row.except(:payer_email).merge(status: MoneyRequests.state(row), payer_hint: hint(row[:payer_email]),
                                     for_viewer: row[:payer_email] == viewer_email)
    end

    # Enough for its owner to know which address to sign in with.
    def hint(email)
      name, domain = email.split("@", 2)
      "#{name[0, name.length > 3 ? 2 : 1]}•••@#{domain}"
    end

    def encode(row) = Base64.urlsafe_encode64("#{row[:created_at].utc.iso8601(6)}|#{row[:id]}", padding: false)

    def decode(cursor)
      at, id = Base64.urlsafe_decode64(cursor).split("|", 2)
      raise ArgumentError unless id && Jwallet::Shared::Ids.uuid?(id)

      [Time.iso8601(at).utc.iso8601(6), id]
    rescue ArgumentError
      raise InvalidRequest, "cursor is not valid"
    end
  end
end
