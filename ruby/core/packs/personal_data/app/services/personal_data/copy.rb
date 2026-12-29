# frozen_string_literal: true

module PersonalData
  # Everything we hold about one buyer, written for them to read: words for
  # names, amounts in whole units, and nobody else's private details beyond
  # what the buyer has already seen in the app.
  class Copy
    # The newest of each kind. More than this would be a shop, not a person.
    LIMIT = 5_000

    MONEY = %i[amount reward_used goal worth when_below at_most_a_month].freeze

    def self.name(profile, column)
      Jwallet::Shared::FieldCipher.default.read(profile[column], context: "buyer_profiles.#{column}:#{profile[:buyer_id]}")
    rescue Jwallet::Shared::FieldCipher::Undecryptable
      nil
    end

    def initialize(db, buyer_id)
      @db = db
      @account = BuyerAccounts.find_row!(db, buyer_id)
      @id = @account[:buyer_id]
    end

    def to_h
      lists = Lists::ALL.transform_values { |sql| @db.fetch(sql, id: @id, email: @account[:email], limit: LIMIT).map { plain(it) } }
      { "about_this_file" => about, "account" => account, "balances" => balances, **lists,
        "messages_with_support" => conversations }
    end

    private

    def about
      { "made_at" => Time.now.utc.iso8601,
        "what_this_is" => "Everything jwallet holds about you. Times are in UTC. Each list has the newest #{LIMIT} entries.",
        "not_included" => "Full card and bank account numbers, and photos of identity documents: our payment processor, " \
                          "Stripe, has those and we never see them. Notes a shop wrote about you: ask that shop. How we " \
                          "scored your payments for fraud: telling would help thieves." }
    end

    def account
      profile = @db[Sequel[:identity][:buyer_profiles]].where(buyer_id: @id).first
      names = if profile
                { "first_name" => self.class.name(profile, :first_name),
                  "last_name" => self.class.name(profile, :last_name) }
              else
                {}
              end
      { "id" => @id, "email" => @account[:email], **names, "country" => profile&.fetch(:country),
        "level" => @db[Sequel[:identity][:buyer_tiers]].where(buyer_id: @id).get(:tier)&.downcase,
        "opened_at" => time(@account[:created_at]), "last_signed_in_at" => time(@account[:last_sign_in_at]) }.compact
    end

    def balances
      @db[Sequel[:wallet][:wallets]].join(Ledger::BALANCES, ledger_account_id: :ledger_account_id).where(owner_id: @id)
                                    .order(:currency).select(:amount, :currency).map { plain(it) }
    end

    # Notes between staff are not part of the conversation.
    def conversations
      requests = @db[Sequel[:help_desk][:requests]].where(email: @account[:email]).exclude(confirmed_at: nil)
      requests.reverse(:created_at).limit(100).map do |request|
        said = @db[Sequel[:help_desk][:messages]].where(request_id: request[:id], internal: false).order(:created_at).map do |row|
          body = Jwallet::Shared::FieldCipher.default.read(row[:body], context: "messages.body:#{row[:id]}")
          { "at" => time(row[:created_at]), "from" => row[:author] == "STAFF" ? "jwallet" : "you", "text" => body }
        end
        { "reference" => request[:reference], "started_at" => time(request[:created_at]), "messages" => said }
      end
    end

    def plain(row)
      row.compact.to_h do |column, value|
        value = time(value) if value.is_a?(Time)
        value = format("%<whole>d.%<cents>02d", whole: value / 100, cents: value % 100) if MONEY.include?(column)
        [column.to_s, value]
      end
    end

    def time(value) = value&.utc&.iso8601
  end
end
