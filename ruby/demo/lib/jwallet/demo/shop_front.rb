# frozen_string_literal: true

require "securerandom"
require "time"

module Jwallet
  module Demo
    # Opens a shop: its owner signs up, applies, passes Stripe's checks and
    # invites the team.
    class ShopFront
      TEAMS = {
        "fern-and-field" => [["Iris Vantongeren", "ADMIN"], ["Samir Holt", "DEVELOPER"], ["Beatrix Lowe", "SUPPORT"],
                             ["Anselm Pryor", "VIEWER"], ["Wren Abbott", "CASHIER"]],
        "northside-books" => [["Gideon Ames", "SUPPORT"], ["Wilhelmina Tate", "ADMIN"]],
        "kestrel-cycles" => [["Rhea Donnelly", "SUPPORT"]]
      }.freeze

      def initialize(actions)
        @actions = actions
        @db = actions.db
        @stripe = actions.stripe
      end

      def open(shop)
        user = sign_up(*shop.owner, shop)
        organisation = Accounts::Organisations.create(@db, user_id: user["id"], key: key, name: shop.name)
        merchant_id = organisation.fetch("test_merchant_id")
        unless shop.trait?("subscribes")
          Billing.set_custom_rates(@db, actor: Actions::ACTOR, merchant_id:, rates: rates(shop),
                                        reason: "Agreed when they joined")
        end
        @actions.world.remember_shop(shop, "merchant_id" => merchant_id, "organisation_id" => organisation["id"],
                                           "owner_id" => user["id"])
        TEAMS.fetch(shop.slug, []).each { |name, role| add_teammate(shop, organisation["id"], name, role) }
        onboard(shop, merchant_id)
        Merchants.create_api_key(@db, merchant_id:, name: "Online shop")
        Catalog::TAX[shop.slug]&.then { |tax| charge_tax(shop, **tax) }
      end

      # Runs these locations and sees no other.
      def add_manager(shop, name, location_ids)
        add_teammate(shop, @actions.world.shop(shop).fetch("organisation_id"), name, "MANAGER", location_ids:)
      end

      # Someone from the team signs in, and the shop's website is using its key.
      def look_in(shop)
        ids = @actions.world.shop(shop)
        members = @db[Accounts::MEMBERSHIPS].where(organisation_id: ids.fetch("organisation_id")).select_map(:user_id)
        members.shuffle(random: Random.new(shop.slug.sum)).each do |user_id|
          touch(Accounts::USERS, { id: user_id }, :last_sign_in_at)
          Timeline.pass(rand(20..300) * 60)
        end
        touch(Merchants::API_KEYS, { merchant_id: ids.fetch("merchant_id") }, :last_used_at)
      end

      def give_rewards(shop, terms)
        ids = @actions.world.shop(shop)
        Rewards.set_program(@db, merchant_id: ids.fetch("merchant_id"), actor: "user:#{ids.fetch('owner_id')}",
                                 terms: { currency: Actions::CURRENCY, **terms })
        note(ids, "rewards.changed", terms.fetch(:kind).downcase)
      end

      def sell_deal(shop, price, value)
        ids = @actions.world.shop(shop)
        Deals.create(@db, actor: "user:#{ids.fetch('owner_id')}", key: key, merchant_id: ids.fetch("merchant_id"),
                          currency: Actions::CURRENCY, price:, value:)
        note(ids, "deal.created", "$#{value / 100} for $#{price / 100}")
      end

      def sell_gift_cards(shop)
        ids = @actions.world.shop(shop)
        GiftCards.set_shop(@db, merchant_id: ids.fetch("merchant_id"), enabled: true)
        note(ids, "gift_cards.on", "")
      end

      def start_code(shop, terms)
        ids = @actions.world.shop(shop)
        Discounts.create(@db, actor: "user:#{ids.fetch('owner_id')}", key: key, merchant_id: ids.fetch("merchant_id"),
                              terms: { currency: Actions::CURRENCY, min_spend: 0, **terms })
        note(ids, "discount.created", terms.fetch(:code))
      end

      def stop_code(shop, code)
        ids = @actions.world.shop(shop)
        merchant_id = ids.fetch("merchant_id")
        id = Discounts.list(@db, merchant_id:).find { it[:code] == code }.fetch(:id)
        Discounts.stop(@db, merchant_id:, id:)
        note(ids, "discount.stopped", code)
      end

      def charge_tax(shop, name:, percent_ppm:, number:)
        merchant_id = @actions.world.shop(shop).fetch("merchant_id")
        rate = Tax.save_rate(@db, merchant_id:, name:, percent_ppm:)
        Tax.update(@db, merchant_id:, default_rate_id: rate[:id], inclusive: false, number:)
      end

      # The newest colleague has not answered yet.
      def invite(shop)
        ids = @actions.world.shop(shop)
        Accounts::Invites.create(@db, user_id: ids.fetch("owner_id"), organisation_id: ids.fetch("organisation_id"),
                                      email: "linnea@#{shop.domain}", role: "SUPPORT")
      end

      private

      # In the business's history, as the owner's doing.
      def note(ids, action, target)
        Jwallet::Shared::Db.transaction(@db) do
          Accounts::Audit.record!(@db, organisation_id: ids.fetch("organisation_id"), user_id: ids.fetch("owner_id"),
                                       action:, target:, detail: {})
        end
      end

      def touch(table, row, column)
        Jwallet::Shared::Db.transaction(@db) { @db[table].where(row).update(column => Sequel::CURRENT_TIMESTAMP) }
      end

      def rates(shop)
        { card_fee_bps: shop.fee_bps, card_fee_fixed: 30, wallet_fee_bps: shop.fee_bps / 2, wallet_fee_fixed: 0 }
      end

      def sign_up(first, last, shop, role: nil)
        email = "#{first.downcase}@#{shop.domain}"
        Jwallet::Shared::Db.transaction(@db) do
          user, = Accounts::Users.find_or_create!(@db, email:, name: "#{first} #{last}")
          yield user if role
          user
        end
      end

      def add_teammate(shop, organisation_id, name, role, location_ids: nil)
        Timeline.pass(rand(4..60) * 60)
        first, last = name.split
        sign_up(first, last, shop, role:) do |user|
          Accounts::Members.add!(@db, organisation_id:, user_id: user["id"], role:, location_ids:)
          Accounts::Audit.record!(@db, organisation_id:, user_id: user["id"], action: "member.joined", target: user["email"],
                                       detail: { role: })
        end
      end

      def onboard(shop, merchant_id)
        first_name, last_name = shop.owner
        email = "#{first_name.downcase}@#{shop.domain}"
        person = { first_name:, last_name:, email: }
        Onboarding.submit_application(@db, actor: Actions::ACTOR, key: key, application: {
                                        merchant_id:, business_type: "company", legal_name: shop.legal_name, country: "US",
                                        support_email: shop.email, representative: person,
                                        people: [person.merge(relationship: "owner")], capabilities: %w[card_payments transfers]
                                      })
        account_id = create_account(shop, merchant_id)
        Onboarding.record_connected_account(@db, merchant_id:, stripe_account_id: account_id)
        unless shop.trait?("onboarding")
          @stripe.control("accounts/#{account_id}/verify", {})
          @stripe.control("accounts/#{account_id}/bank", Paydays.bank(shop))
        end
        refresh(account_id)
      end

      def create_account(shop, merchant_id)
        request = Onboarding.connected_account_request(@db, merchant_id)
        @stripe.post("accounts", {
                       country: "US", email: shop.email, business_type: "company", business_profile: { name: shop.name },
                       controller: { stripe_dashboard: { type: "express" }, fees: { payer: "application" },
                                     losses: { payments: "application" }, requirement_collection: "stripe" },
                       capabilities: request["requested_capabilities"].to_h { |name| [name, { requested: true }] },
                       settings: { payouts: { schedule: { interval: "manual" } } }, metadata: { jwallet_merchant_id: merchant_id }
                     }, key: request["idempotency_key"]).fetch("id")
      end

      def refresh(account_id)
        account = @stripe.get("accounts/#{account_id}")
        lists = %w[currently_due eventually_due past_due pending_verification]
        requirements = lists.to_h { |k| [k, Array(account.dig("requirements", k))] }
                            .merge(account["requirements"].to_h.slice("disabled_reason", "current_deadline"))
        snapshot = account.slice("id", "charges_enabled", "payouts_enabled", "details_submitted", "capabilities")
                          .merge("requirements" => requirements, "payout_account" => payout_account(account))
        Onboarding.apply_account(@db, snapshot:, observed_at: (Timeline.moment || Time.now).utc.iso8601(6))
      end

      # As stripe_bridge reports it.
      def payout_account(account)
        bank = Array(account.dig("external_accounts", "data")).find { it["default_for_currency"] } or return nil
        { "id" => bank["id"], "kind" => bank["object"], "name" => bank["bank_name"], "last4" => bank["last4"],
          "fingerprint" => bank["fingerprint"], "instant" => bank["available_payout_methods"].include?("instant") }
      end

      def key = SecureRandom.uuid
    end
  end
end
