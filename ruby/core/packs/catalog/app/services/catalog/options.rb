# frozen_string_literal: true

require "securerandom"

module Catalog
  # Size, milk, extras: groups of choices on a product.
  module Options
    KINDS = %w[ONE ANY].freeze
    MAX_GROUPS = 6
    MAX_CHOICES = 20
    MAX_NAME = 40

    module_function

    # Tidied groups, with an id for whatever is new.
    def check!(groups)
      raise InvalidRequest, "a product has at most #{MAX_GROUPS} options" if groups.size > MAX_GROUPS

      checked = groups.map { group!(it) }
      unique!(checked, "options")
      checked
    end

    # The chosen choices, in the product's own order. ids is every choice picked.
    def pick!(product, ids)
      groups = product[:options]
      known = groups.flat_map { |group| group["choices"].map { it["id"] } }
      raise Gone, "#{product[:name]} is no longer sold that way" unless ids.uniq == ids && (ids - known).empty?

      groups.flat_map do |group|
        chosen = group["choices"].select { ids.include?(it["id"]) }
        fits = group["kind"] == "ANY" || chosen.size == 1
        raise Gone, "#{product[:name]} is no longer sold that way" unless fits && chosen.all? { it["available"] }

        chosen
      end
    end

    def group!(group)
      raise InvalidRequest, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(group[:kind])

      choices = group[:choices].map { choice!(it) }
      least = group[:kind] == "ONE" ? 2 : 1
      unless choices.size.between?(least, MAX_CHOICES)
        raise InvalidRequest, "#{group[:name]} needs #{least} to #{MAX_CHOICES} choices"
      end

      unique!(choices, "choices of #{group[:name]}")
      { "id" => id(group), "name" => name!(group), "kind" => group[:kind], "choices" => choices }
    end

    def choice!(choice)
      price = choice[:price]
      raise InvalidRequest, "a choice adds 0 to #{MAX_PRICE}" unless price.is_a?(Integer) && price.between?(0, MAX_PRICE)

      { "id" => id(choice), "name" => name!(choice), "price" => price, "available" => choice[:available] != false }
    end

    def name!(named)
      name = Catalog.name!(named[:name], max: MAX_NAME, what: "an option's name")
      name.empty? ? raise(InvalidRequest, "every option and choice needs a name") : name
    end

    def id(given) = given[:id].to_s.match?(/\A[a-z0-9]{6}\z/) ? given[:id] : SecureRandom.alphanumeric(6).downcase

    def unique!(list, what)
      %w[id name].each do |field|
        raise InvalidRequest, "two #{what} have the same #{field}" if list.map { it[field].downcase }.uniq.size < list.size
      end
    end
    private_class_method :group!, :choice!, :name!, :id, :unique!
  end
end
