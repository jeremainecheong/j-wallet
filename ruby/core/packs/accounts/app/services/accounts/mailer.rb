# frozen_string_literal: true

module Accounts
  # The one place this pack hands messages to email. Called inside the
  # transaction that creates the code or invite. Delivery arrives with the
  # mailer gem; until then codes and links are only shown on screen where
  # JWALLET_SHOW_SIGN_IN_CODES=1.
  module Mailer
    module_function

    def sign_in_code(_db, sign_in_id:, email:, code:); end

    def invite(_db, invite_id:, email:, organisation:, inviter:, role:, token:); end
  end
end
