# frozen_string_literal: true

# What the rules (ruby/gems/jwallet-policy) call the endpoint being asked for,
# and what somebody hears whose role may not use it.
module Permitted
  private

  # "till/refunds#create"
  def asked_action = "#{controller_path}##{action_name}"

  def not_permitted(message = "Your role does not allow this. Ask an owner or admin of your team.")
    api_error(403, "permission_error", "permission_denied", message)
  end
end
