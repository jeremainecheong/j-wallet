# frozen_string_literal: true

# The addresses of online stores and the orders placed in them, on the same
# site as payment links.
module StoreLinks
  module_function

  def store(slug) = at("/s/#{slug}")
  def order(code) = at("/o/#{code}")
  def at(path) = URI.join(ENV.fetch("PAYMENT_LINK_BASE_URL", "http://localhost:3000/pay"), path).to_s
  private_class_method :at
end
