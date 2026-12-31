# frozen_string_literal: true

module Customers
  # Messages a shop writes. Rows keep the words they were sent with: rewriting
  # an automatic message ends it and starts another.
  module Campaigns
    ONCE = %w[ALL REGULAR NEW OCCASIONAL LAPSED ONE].freeze
    AUTOMATIC = %w[LAPSED VISITS FIRST].freeze
    # Sent before the call returns; the sweep does the rest of a large group.
    AT_ONCE = 100

    module_function

    def send_once(db, actor:, key:, merchant_id:, audience:, title:, body:, customer_id: nil, payment_link_id: nil,
                  shows_reward: false)
      raise InvalidRequest, "audience must be one of #{ONCE.join(', ')}" unless ONCE.include?(audience)

      merchant = Merchants.find!(db, merchant_id)
      values = { audience:, customer_id: (customer_id if audience == "ONE"), payment_link_id:, shows_reward:,
                 **Text.message!(title, body) }
      Customers.sync(db, merchant_id:)
      id = Jwallet::Shared::Db.transaction(db) do
        Idempotency.run(db, actor: "merchant:#{merchant_id}", operation: "customers.send", key:, params: values) do
          Merchants.lock_active!(db, merchant[:id])
          Features.require!("customer_messages", merchant[:id])
          check_link!(db, merchant_id, payment_link_id)
          check_reach!(db, merchant_id, audience, customer_id)
          { "id" => db[CAMPAIGNS].returning(:id).insert(merchant_id:, kind: "ONCE", status: "SENDING", created_by: actor,
                                                        **values).first[:id] }
        end
      end.fetch("id")
      Delivery.new(db, id).batch(AT_ONCE)
      id
    end

    # LAPSED: when a customer has been away for the shop's lapsed_days.
    # VISITS: after visit number after_visits. FIRST: after_days after a first
    # visit, to those who have not been back. Only what happens from now on
    # counts, so turning it on never writes to everyone who left long ago.
    def set_automatic(db, actor:, merchant_id:, audience:, title:, body:, after_visits: nil, after_days: nil,
                      payment_link_id: nil, shows_reward: false)
      raise InvalidRequest, "audience must be one of #{AUTOMATIC.join(', ')}" unless AUTOMATIC.include?(audience)

      values = { audience:, after_visits: (within!("after_visits", after_visits, 2..100) if audience == "VISITS"),
                 after_days: (within!("after_days", after_days, 2..30) if audience == "FIRST"),
                 payment_link_id:, shows_reward:, **Text.message!(title, body) }
      Jwallet::Shared::Db.transaction(db) do
        Merchants.lock_active!(db, merchant_id)
        Features.require!("customer_messages", merchant_id)
        check_link!(db, merchant_id, payment_link_id)
        current = db[CAMPAIGNS].where(merchant_id:, audience:, status: "ON").for_update.first
        next current[:id] if current&.slice(*values.keys) == values

        finish(db, current[:id]) if current
        db[CAMPAIGNS].returning(:id).insert(merchant_id:, kind: "AUTOMATIC", status: "ON", created_by: actor, **values).first[:id]
      end
    end

    def stop_automatic(db, merchant_id:, audience:)
      Merchants.find!(db, merchant_id)
      db[CAMPAIGNS].where(merchant_id:, audience:, status: "ON").update(status: "DONE", done_at: Sequel::CURRENT_TIMESTAMP)
    end

    def finish(db, id) = db[CAMPAIGNS].where(id:).update(status: "DONE", done_at: Sequel::CURRENT_TIMESTAMP)

    def within!(name, number, range)
      return number if number.is_a?(Integer) && range.cover?(number)

      raise InvalidRequest, "#{name} must be between #{range.min} and #{range.max}"
    end

    def check_link!(db, merchant_id, id)
      return if id.nil? || PaymentLinks.find!(db, merchant_id:, id:)[:status] == "ACTIVE"

      raise InvalidRequest, "that payment link is closed"
    end

    def check_reach!(db, merchant_id, audience, customer_id)
      people = Directory.new(db, merchant_id).people
      if audience == "ONE"
        person = people.where(id: Directory.new(db, merchant_id).row!(customer_id)[:id]).first
        unless person&.fetch(:messages)
          raise NotSendable.new("this customer has not agreed to messages",
                                code: "customer_not_reachable")
        end
      end
      people = people.where(id: customer_id) if audience == "ONE"
      people = people.where(group: audience) if Groups::ALL.include?(audience)
      return unless people.where(:reachable).empty?

      raise NotSendable.new("everyone who agreed to messages already got one from you in the last #{REST_DAYS} days, " \
                            "or nobody here has agreed yet", code: "nobody_to_message")
    end
    private_class_method :within!, :check_link!, :check_reach!
  end
end
