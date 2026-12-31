# frozen_string_literal: true

# A feature's switch for the ops console (web/lib/ops/features.ts).
module FeatureJson
  module_function

  def feature(feature)
    { **feature.to_h.slice(:key, :name, :about, :off, :inside, :stopped, :percentage, :shops_on, :shops_off, :version),
      updated_at: time(feature.updated_at_unix),
      # Only about a shop that was asked for.
      **(feature.because.empty? ? {} : { on: feature.on, because: feature.because }) }
  end

  def page(page)
    { feature: feature(page.feature), may_act: page.may_act,
      shops: page.shops.map { { id: it.merchant_id, name: it.name, mode: it.mode, on: it.enabled } },
      changes: page.changes.map { change(it) } }
  end

  def change(change)
    { id: change.id, action: change.action, percentage: change.percentage, note: change.note,
      shop: (change.shop_name.presence || change.merchant_id if change.merchant_id.present?),
      by: change.by.presence, at: time(change.created_at_unix) }
  end

  def time(unix) = unix.zero? ? nil : Time.at(unix).utc.iso8601
end
