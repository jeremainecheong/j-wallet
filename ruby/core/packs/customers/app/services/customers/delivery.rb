# frozen_string_literal: true

module Customers
  # Sends one campaign, a batch at a time. Whether somebody may still be
  # written to is decided by updating their consent row, in the transaction
  # that queues the email: a tap on "stop" either comes first and nothing goes
  # out, or comes after and is about the next one.
  class Delivery
    # An automatic message that could not go out at its moment is dropped after this.
    LATE_DAYS = 3
    # A thank-you waits until the customer has left the counter.
    AFTER_VISIT_MINUTES = 60
    EXPIRES_DAYS = 2
    SAME_VISIT_HOURS = 12

    def initialize(db, campaign_id)
      @db = db
      @campaign = db[CAMPAIGNS].where(id: campaign_id).first!
      @merchant = Merchants.find!(db, @campaign[:merchant_id])
    end

    # Returns how many messages were sent. A ONCE campaign is done when a
    # batch finds nobody left.
    def batch(limit = 100)
      return 0 if @campaign[:status] == "DONE" || @merchant[:status] != "ACTIVE"
      # It waits, and goes on where it was. An automatic one drops who it was too late for.
      return 0 unless Features.on?("customer_messages", @merchant[:id])

      Jwallet::Shared::Db.transaction(@db) do
        people = due.limit(limit).all
        sent = send_to(people)
        Campaigns.finish(@db, @campaign[:id]) if @campaign[:kind] == "ONCE" && people.size < limit
        sent
      end
    end

    private

    def due
      people = Directory.new(@db, @merchant[:id]).people.where(:reachable).order(:last_visit_at, :id)
      people = case @campaign[:audience]
               when "ALL" then people
               when "ONE" then people.where(id: @campaign[:customer_id])
               when "VISITS" then after_visit(people)
               when "FIRST" then after_first(people)
               when "LAPSED" then @campaign[:kind] == "ONCE" ? people.where(group: "LAPSED") : just_lapsed(people)
               else people.where(group: @campaign[:audience])
               end
      people.exclude(@db[MESSAGES].where(customer_id: Sequel[:people][:id], occasion:).exists)
    end

    # Went past the limit since the message was turned on. This comes at the
    # time of day they were last in, which is when they tend to come.
    def just_lapsed(people)
      lapsed_at = Sequel.lit("last_visit_at + ? * INTERVAL '1 day'", Customers.lapsed_days(@db, @merchant[:id]))
      people.where(group: "LAPSED").where(lapsed_at > recently)
    end

    # The visit counts for a while after, in case two came close together.
    def after_visit(people)
      number = @campaign[:after_visits]
      people.where(visits: number..(number + 1)).where(Sequel[:last_visit_at] > recently)
            .where(Sequel.lit("last_visit_at < now() - INTERVAL '#{AFTER_VISIT_MINUTES} minutes'"))
    end

    # Only ever in on one day, and that was after_days ago, at this time of day. Two orders on it are one visit here.
    def after_first(people)
      due_at = Sequel.lit("first_visit_at + ? * INTERVAL '1 day'", @campaign[:after_days])
      people.where(Sequel.lit("? <= now() AND ? > ?", due_at, due_at, recently))
            .where(Sequel.lit("last_visit_at < first_visit_at + INTERVAL '#{SAME_VISIT_HOURS} hours'"))
    end

    def recently = Sequel.lit("GREATEST(?::TIMESTAMPTZ, now() - INTERVAL '#{LATE_DAYS} days')", @campaign[:created_at])

    # What makes this message the same as one already sent.
    def occasion
      return @campaign[:id] if @campaign[:kind] == "ONCE"
      return "VISITS/#{@campaign[:after_visits]}" if @campaign[:audience] == "VISITS"
      return "FIRST" if @campaign[:audience] == "FIRST"

      Sequel.lit("'LAPSED/' || people.visits::STRING")
    end

    def occasion_of(person)
      @campaign[:audience] == "LAPSED" && @campaign[:kind] == "AUTOMATIC" ? "LAPSED/#{person[:visits]}" : occasion
    end

    def send_to(people)
      allowed = claim(people)
      people = people.select { allowed.key?(it[:buyer_id]) }
      return 0 if people.empty?

      ids = people.to_h { [it[:buyer_id], SecureRandom.uuid] }
      @db[MESSAGES].multi_insert(people.map { message(it).merge(id: ids.fetch(it[:buyer_id])) })
      names = Identity.first_names(@db, ids.keys)
      emails = @db[BuyerAccounts::ACCOUNTS].where(buyer_id: ids.keys).select_hash(:buyer_id, :email)
      rewards = @campaign[:shows_reward] ? Rewards.waiting(@db, merchant_id: @merchant[:id], buyer_ids: ids.keys) : {}
      ids.each do |buyer_id, id|
        write(id, buyer_id, emails[buyer_id], allowed.fetch(buyer_id), name: names[buyer_id], reward: rewards[buyer_id])
      end
      ids.size
    end

    # Buyer id => the code in their stop link, for those who may be written to now.
    def claim(people)
      return {} if people.empty?

      @db[CONSENTS].where(merchant_id: @merchant[:id], buyer_id: people.map { it[:buyer_id] }, messages: true)
                   .where(Sequel.lit("last_message_at IS NULL OR last_message_at < now() - INTERVAL '#{REST_DAYS} days'"))
                   .returning(:buyer_id, :stop_code).update(last_message_at: Sequel::CURRENT_TIMESTAMP)
                   .to_h { [it[:buyer_id], it[:stop_code]] }
    end

    def message(person)
      { campaign_id: @campaign[:id], customer_id: person[:id], merchant_id: @merchant[:id], buyer_id: person[:buyer_id],
        occasion: occasion_of(person) }
    end

    def write(id, buyer_id, email, stop_code, **personal)
      notify(id, buyer_id)
      return unless email

      data = { merchant: @merchant[:name], title: @campaign[:title], body: @campaign[:body], stop_code:, link_code:,
               **personal }.compact
      Jwallet::Mailer.enqueue(@db, template: "shop_message", to: email, dedupe_key: "shop_message/#{id}",
                                   owner: "buyer:#{buyer_id}", data:, expires_at: Time.now + (EXPIRES_DAYS * 86_400))
    end

    # A lock screen never says which shop somebody goes to, unless they asked it to. Without a payment link a tap
    # opens the buyer's list of shops, where each one can be stopped.
    def notify(id, buyer_id)
      Jwallet::Mailer::Push::Queue.enqueue(
        @db, owners: ["buyer:#{buyer_id}"], category: "shops", dedupe_key: "shop_message/#{id}",
             plain: { title: "A message from a shop", body: "Someone you buy from wrote to you." },
             detailed: { title: @merchant[:name], body: @campaign[:title] },
             path: link_code ? "/pay/#{link_code}" : "/wallet?view=account#shops", tag: "shop/#{@merchant[:id]}",
             expires_at: Time.now + (EXPIRES_DAYS * 86_400)
      )
    end

    # The payment link behind the button, unless it was closed since.
    def link_code
      return @link_code if defined?(@link_code)

      link = @campaign[:payment_link_id] && PaymentLinks.find!(@db, merchant_id: @merchant[:id], id: @campaign[:payment_link_id])
      @link_code = link && link[:status] == "ACTIVE" ? link[:code] : nil
    end
  end
end
