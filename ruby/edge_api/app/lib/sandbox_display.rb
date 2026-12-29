# frozen_string_literal: true

# Whether sign-in codes and invite links may be shown on screen instead of
# only being emailed. For sandboxes; never set the variable in production.
module SandboxDisplay
  module_function

  def on? = ENV["JWALLET_SHOW_SIGN_IN_CODES"] == "1"
end
