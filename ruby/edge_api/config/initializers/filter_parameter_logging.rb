# frozen_string_literal: true

# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += %i[
  passw email secret token _key crypt salt certificate otp ssn cvv cvc
  first_name last_name legal_name evidence
]
# Whole names only: sign-in codes, staff PINs, and GraphQL variables, which carry whatever
# the operation needs (addresses, codes, names). What support typed to find a
# customer, and what they wrote about one.
Rails.application.config.filter_parameters += [/\Acode\z/, /\Apin\z/, /\Avariables\z/, /\Atext\z/, /\Anote\z/]
