# frozen_string_literal: true

require "digest"
require "json"

module Features
  # All switches at one moment. Never changes, so whoever holds one gets the
  # same answer every time.
  class Snapshot
    Switch = Data.define(:stopped, :percentage, :version, :shops)

    attr_reader :stamp

    def self.parse(stamp:, switches:, shops:)
      shops = JSON.parse(shops || "[]").group_by(&:first).transform_values { |rows| rows.to_h { |_, id, on| [id, on] } }
      switches = JSON.parse(switches || "[]").to_h do |key, stopped, percentage, version|
        [key, Switch.new(stopped:, percentage:, version:, shops: shops.fetch(key, {}).freeze)]
      end
      new(stamp, switches)
    end

    # From 0 to 99, always the same for a shop and a feature. Raising a
    # percentage therefore only adds shops, and another feature starts with others.
    def self.place(key, merchant_id) = Digest::SHA256.digest("#{key}:#{merchant_id}").unpack1("Q>") % 100

    def initialize(stamp, switches)
      @stamp = stamp
      @switches = Catalog::ALL.to_h do |feature|
        untouched = Switch.new(stopped: false, percentage: feature.percentage, version: 0, shops: {}.freeze)
        [feature.key, switches.fetch(feature.key, untouched)]
      end.freeze
    end

    def switch(key) = @switches.fetch(key)

    def on?(key, merchant_id)
      switch = @switches.fetch(key)
      return false if switch.stopped
      return switch.percentage == 100 if switch.shops.empty? && [0, 100].include?(switch.percentage)

      id = merchant_id.to_s.downcase
      switch.shops.fetch(id) { switch.percentage == 100 || Snapshot.place(key, id) < switch.percentage }
    end

    # What decided: stopped, shop or percentage.
    def because(key, merchant_id)
      switch = @switches.fetch(key)
      return "stopped" if switch.stopped

      switch.shops.key?(merchant_id.to_s.downcase) ? "shop" : "percentage"
    end

    def any?(key)
      switch = @switches.fetch(key)
      !switch.stopped && (switch.percentage.positive? || switch.shops.value?(true))
    end

    # The features that more shops have than before.
    def turned_on_since(before) = @switches.keys.select { more?(before.switch(it), @switches[it]) }

    private

    def more?(before, now)
      (before.stopped && !now.stopped) || now.percentage > before.percentage ||
        before.shops.any? { |id, on| !on && now.shops[id] != false } || now.shops.any? { |id, on| on && !before.shops[id] }
    end
  end
end
