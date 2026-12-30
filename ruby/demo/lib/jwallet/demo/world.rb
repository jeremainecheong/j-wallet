# frozen_string_literal: true

require "digest"
require "json"

module Jwallet
  module Demo
    # What the demo remembers about the world it built, in its own schema: the
    # ids behind the cast, and which Stripe fake holds the other half of the
    # books. The row's presence also marks the database as the demo's own.
    class World
      TABLE = Sequel[:demo][:world]

      def self.prepare!(admin)
        admin.run("CREATE SCHEMA IF NOT EXISTS demo")
        admin.run(<<~SQL)
          CREATE TABLE IF NOT EXISTS demo.world (
            id INT8 PRIMARY KEY CHECK (id = 1), status STRING NOT NULL, facts JSONB NOT NULL DEFAULT '{}',
            started_at TIMESTAMPTZ NOT NULL DEFAULT now(), built_at TIMESTAMPTZ
          )
        SQL
        admin.run("CREATE TABLE IF NOT EXISTS demo.moments (wall TIMESTAMPTZ PRIMARY KEY, story TIMESTAMPTZ NOT NULL)")
      end

      # Who is in the story. A world built with other people in it cannot go on with these.
      def self.cast = Digest::SHA256.hexdigest([*Catalog::SHOPS, *Catalog.crowd].map(&:slug).sort.join(" "))[0, 16]

      def self.load(admin)
        row = admin[TABLE].first or return nil
        facts = row[:facts].is_a?(String) ? JSON.parse(row[:facts]) : row[:facts].to_h
        new(facts, status: row[:status])
      end

      attr_reader :shops, :buyers, :links, :status
      attr_accessor :stripe_seed

      def initialize(facts = {}, status: "BUILDING")
        @shops = facts.fetch("shops", {})
        @buyers = facts.fetch("buyers", {})
        @links = facts.fetch("links", {})
        @stripe_seed = facts["stripe_seed"]
        @cast = facts["cast"]
        @status = status
        @lock = Mutex.new
      end

      def ready? = status == "READY"
      def same_cast? = @cast == World.cast
      def shop(who) = shops.fetch(slug(who))
      def buyer(who) = buyers.fetch(slug(who))
      def remember_shop(who, facts) = @lock.synchronize { (shops[slug(who)] ||= {}).merge!(facts) }
      def remember_buyer(who, facts) = @lock.synchronize { (buyers[slug(who)] ||= {}).merge!(facts) }

      def link(what) = links.fetch(slug(what))
      def remember_link(what, facts) = @lock.synchronize { (links[slug(what)] ||= {}).merge!(facts) }

      def save(admin, status:)
        @status = status
        facts = Sequel.cast(JSON.generate(shops:, buyers:, links:, stripe_seed:, cast: World.cast), :jsonb)
        built_at = ready? ? Sequel::CURRENT_TIMESTAMP : nil
        admin[TABLE].insert_conflict(target: :id, update: { status:, facts:, built_at: })
                    .insert(id: 1, status:, facts:, built_at:)
      end

      private

      def slug(who) = who.respond_to?(:slug) ? who.slug : who.to_s
    end
  end
end
