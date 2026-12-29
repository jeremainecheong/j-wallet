# frozen_string_literal: true

module Jwallet
  module Mailer
    # Every email J-Wallet can send. A template takes the queued data (string
    # keys, amounts in minor units) and returns Content. Keep the wording
    # that of the product: what happened, what it means for the reader, what
    # to do next.
    module Templates
      Template = Data.define(:name, :category, :needs, :secrets, :build)

      class Unknown < StandardError; end

      BUYER_REASON = "You are getting this because you have a jwallet account."
      SECURITY_REASON = "We always send security notices, whatever your email choices are."
      MERCHANT_REASON = "You are getting this because you manage a shop on jwallet."

      # The links a template may use.
      Links = Data.define(:base) do
        def wallet = "#{base}/wallet"
        def activity = "#{base}/wallet?view=activity"
        def cards = "#{base}/wallet?view=cards"
        def account = "#{base}/wallet?view=account"
        def requests = "#{base}/wallet?view=requests"
        def planned = "#{base}/wallet?view=planned"
        def spending = "#{base}/wallet?view=spending"
        def pot(id) = "#{base}/wallet?view=pots&pot=#{id}"
        def request(id) = "#{base}/requests/#{id}"
        def shops = "#{base}/wallet?view=account#shops"
        def pay(code) = "#{base}/pay/#{code}"
        def stop(code) = "#{base}/stop/#{code}"
        def stop_at_once(code) = "#{base}/stop/#{code}/at-once"
        def subscription(id) = "#{base}/subscriptions/#{id}"
        def gift_card(code) = "#{base}/g/#{code}"
        def store_order(code) = "#{base}/o/#{code}"
        def dashboard = "#{base}/dashboard"
        def payout(id) = "#{base}/dashboard/payouts/#{id}"
        def payouts = "#{base}/dashboard/payouts"
        def dispute(id) = "#{base}/dashboard/disputes/#{id}"
        def invoice(code) = "#{base}/i/#{code}"
        def shop_invoice(id) = "#{base}/dashboard/invoices/#{id}"
        def report(from, to) = "#{base}/dashboard/reports?period=custom&from=#{from}&to=#{to}"
        def statement(month) = "#{base}/dashboard/reports/statement?month=#{month}"
        def report_emails = "#{base}/dashboard/reports?emails=1"
        def billing = "#{base}/dashboard/billing"
        def help(token) = "#{base}/help/requests/#{token}"
        def invite(token) = "#{base}/invite/#{token}"
      end

      ALL = {} # rubocop:disable Style/MutableConstant -- filled below, then frozen

      module_function

      def define(name, category, needs: [], secrets: [], &build)
        ALL[name] = Template.new(name:, category: Categories.fetch(category), needs:, secrets:, build:)
      end
      private_class_method :define

      def fetch(name) = ALL.fetch(name.to_s) { raise Unknown, "no email template #{name}" }

      def content(name, data, web_base_url:)
        fetch(name).build.call(data, Links.new(base: web_base_url))
      end

      def money(data, key = "amount_minor") = Format.money(data.fetch(key), data.fetch("currency"))

      # --- Signing in ---

      SIGN_IN = lambda do |data, area|
        code = data.fetch("code")
        # The code leads the subject so a phone's notification is enough.
        Content.new(
          subject: "#{code} is your jwallet code", preview: "Use it within 10 minutes to sign in.",
          eyebrow: "Sign in", title: "Here is your code",
          blocks: [[:text, "Enter it to sign in to your #{area}."], [:code, code],
                   [:text, "It works once, for 10 minutes."],
                   [:note, "Did not ask for this? You can ignore it: nobody can sign in without the code. Never share it. " \
                           "We will not ask you for it."]],
          reason: "Someone entered this address on the jwallet sign-in page."
        )
      end

      define("sign_in_code", "sign_in", secrets: %w[code]) { |d, _| SIGN_IN.call(d, "wallet") }
      define("team_sign_in_code", "sign_in", secrets: %w[code]) { |d, _| SIGN_IN.call(d, "dashboard") }

      define("team_invite", "account", needs: %w[organisation inviter role], secrets: %w[token]) do |d, links|
        Content.new(
          subject: "#{d['inviter']} invited you to #{d['organisation']}",
          preview: "Join the team on jwallet. The invite works for 7 days.",
          eyebrow: "Team invite", title: "Join #{d['organisation']}",
          blocks: [[:text, "#{d['inviter']} invited you to help run #{d['organisation']} on jwallet."],
                   [:rows, [["Your role", d["role"].to_s.downcase.capitalize], ["Invite works for", "7 days"]]],
                   [:button, "Accept invite", links.invite(d.fetch("token"))],
                   [:note, "Not expecting this? Ignore it and nothing happens."]],
          reason: "#{d['inviter']} entered this address to invite you."
        )
      end
    end
  end
end

require_relative "templates/rewards"
require_relative "templates/buyers"
require_relative "templates/savings"
require_relative "templates/shops"
require_relative "templates/stores"
require_relative "templates/gift_cards"
require_relative "templates/security"
require_relative "templates/subscriptions"
require_relative "templates/merchants"
require_relative "templates/invoices"
require_relative "templates/help"
require_relative "templates/personal_data"
require_relative "templates/reports"
Jwallet::Mailer::Templates::ALL.freeze
