# frozen_string_literal: true

# The switches staff turn features on and off with (core's packs/features).
#
#   GET   /ops/features               every feature; with merchant_id also what that shop has, and why
#   GET   /ops/features/:key          one, with the shops decided about one by one and its history
#   POST  /ops/features/:key/changes  action, note, and version, merchant_id or percentage as the action needs
class OpsFeaturesController < ApplicationController
  include OpsWriting

  WORDS = { role: "Your role can look, but not change a switch.", closed: "That cannot be changed now.",
            missing: "We could not find that feature or shop." }.freeze
  # No percentage, or one that is no whole number, must not count as 0.
  NONE = -1

  def index
    found = features.list_features(V1::ListFeaturesRequest.new(staff:, merchant_id: text(:merchant_id)), deadline:)
    render json: { features: found.features.map { FeatureJson.feature(it) }, may_act: found.may_act }
  end

  def show = render(json: FeatureJson.page(features.get_feature(V1::GetFeatureRequest.new(staff:, key: text(:key)), deadline:)))

  def change
    request = V1::ChangeFeatureRequest.new(staff:, key: text(:key), action: text(:change), note: text(:note),
                                           merchant_id: text(:merchant_id), version: whole(:version, 0),
                                           percentage: whole(:percentage, NONE))
    render json: FeatureJson.page(features.change_feature(request, deadline:))
  rescue GRPC::Aborted
    refuse(:conflict, "CHANGED", "Somebody changed this switch a moment ago. Have another look before you turn more on.")
  end

  private

  def features = CoreClient.features
  def deadline = CoreClient.deadline

  def whole(name, otherwise)
    number = Integer(params[name].to_s, 10, exception: false)
    number&.between?(0, 1_000_000_000) ? number : otherwise
  end
end
