# frozen_string_literal: true

# Date-named API versions, Stripe style. A request picks one with the
# JWallet-Version header; without it, it gets the latest. Each breaking change
# is a Change registered under the version that introduced it, and knows how
# to turn a response object back into the shape older versions expect.
# Responses are built for LATEST and then downgraded change by change, newest
# first, until they reach the requested version. Code paths therefore only
# ever speak the latest version.
module ApiVersion
  HEADER = "JWallet-Version"

  # A breaking change. downgrade receives an object Hash (string keys, with
  # "object" naming its type) in the newer shape and returns the older shape.
  Change = Struct.new(:description, :downgrade)

  # Oldest first. Add a version with the changes it introduces.
  CHANGES = {
    "2026-12-06" => [] # first version
  }.freeze

  VERSIONS = CHANGES.keys.freeze
  LATEST = VERSIONS.last

  class Unknown < StandardError; end

  module_function

  def resolve(requested)
    return LATEST if requested.blank?
    unless VERSIONS.include?(requested)
      raise Unknown,
            "unknown API version #{requested}; known versions are #{VERSIONS.join(', ')}"
    end

    requested
  end

  # Applies, newest first, every change introduced after the target version.
  def downgrade(object, to:, changes: CHANGES)
    changes.select { |version, _| version > to }.sort.reverse.flat_map(&:last).reduce(object) do |obj, change|
      change.downgrade.call(obj)
    end
  end
end
