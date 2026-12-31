# frozen_string_literal: true

require "json"
require "logger"
require "jwallet/policy"
require "jwallet/shared"

require_relative "mailer/config"
require_relative "mailer/vault"
require_relative "mailer/categories"
require_relative "mailer/preferences"
require_relative "mailer/format"
require_relative "mailer/message"
require_relative "mailer/layout"
require_relative "mailer/templates"
require_relative "mailer/queue"
require_relative "mailer/contacts"
require_relative "mailer/push"
require_relative "mailer/demo_inbox"

module Jwallet
  # Emails J-Wallet sends to buyers and merchants, and the notifications on
  # their phones (Push).
  #
  # Queueing is a database write, so it commits or rolls back with the change
  # the email is about:
  #
  #   Jwallet::Shared::Db.transaction(db) do
  #     ...
  #     Jwallet::Mailer.enqueue(db, template: "sign_in_code", to: email, dedupe_key: "sign_in_code/#{id}",
  #                                 secrets: { code: }, expires_at: Time.now + 600)
  #   end
  #
  # bin/sender delivers what is queued, through the provider in MAIL_PROVIDER.
  module Mailer
    class ConfigurationError < StandardError; end

    @connecting = Mutex.new

    class << self
      # Queues one email. Returns its id, or nil when there is nothing to
      # send: the key was already queued, or the owner turned this category
      # off. See Queue.enqueue.
      def enqueue(db, **) = Queue.enqueue(db, **)

      # The finished email for a template and its data (secrets merged in).
      def render(template, data, id:, to:, config: Mailer.config)
        content = Templates.content(template, data, web_base_url: config.web_base_url)
        layout = Layout.new(content, web_base_url: config.web_base_url)
        Message.new(id:, to:, from: config.from, reply_to: config.reply_to, subject: content.subject.gsub(/\s+/, " "),
                    preview: content.preview, html: layout.html, text: layout.text, stop_url: content.stop_url)
      end

      # One pool, however many consumer threads ask for it first.
      def db = @db || @connecting.synchronize { @db ||= Jwallet::Shared::Db.connect }

      attr_writer :db, :config, :logger

      def config = @config ||= Config.from_env

      # Never logs addresses, subjects or codes: only email ids.
      def logger = @logger ||= Logger.new($stdout.tap { it.sync = true }, progname: "mailer")
    end
  end
end
