# frozen_string_literal: true

module Jwallet
  module Demo
    # Lets a visitor in as one of the cast, by the same means a real person
    # gets in: a one-time code, a dashboard session, a console session.
    class Door
      OPERATOR = { email: "nadia.brook@jwallet.example", name: "Nadia Brook", role: "ADMIN" }.freeze
      MERCHANT = "fern-and-field"
      # The device the owner's settings page lists.
      BROWSER = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) " \
                "Chrome/143.0.0.0 Safari/537.36"

      def initialize(db:, admin:, world:)
        @db = db
        @admin = admin
        @world = world
      end

      # The web server exchanges the code for a session, as the sign-in form does.
      def buyer
        email = Catalog::INES.email
        # Visitors share this address and would meet its limits. Earlier codes
        # keep working: another visitor may be on the way in with one.
        @admin[BuyerAccounts::CODES].where(email:).update(created_at: Sequel.lit("now() - INTERVAL '2 days'"))
        started = BuyerAccounts.start_sign_in(@db, email:)
        # Nor should each visitor leave a code in her inbox.
        @admin[Mailer::Queue::TABLE].where(dedupe_key: "sign_in_code/#{started['sign_in_id']}").delete
        started.slice("sign_in_id", "code").merge("email" => email, "name" => Catalog::INES.name)
      end

      def merchant
        shop = @world.shop(MERCHANT)
        session = Jwallet::Shared::Db.transaction(@db) do
          Accounts::Sessions.create!(@db, user_id: shop.fetch("owner_id"), user_agent: BROWSER)
        end
        { "name" => Catalog.shop(MERCHANT).name, "merchant_id" => shop.fetch("merchant_id"), "session_token" => session["token"],
          "session_expires_at" => session["expires_at"].to_i }
      end

      def self.operator_id(db)
        db[Operators::TABLE].where(email: OPERATOR[:email]).get(:id) ||
          Operators.create(db, **OPERATOR, actor: "demo").fetch("operator_id")
      end

      def operator
        session = Operators.open_session(@db, operator_id: self.class.operator_id(@db), via: "demo")
        { "name" => OPERATOR[:name], "session_token" => session["token"], "session_expires_at" => session["expires_at"].to_i }
      end
    end
  end
end
