# frozen_string_literal: true

module Accounts
  # The one place this pack hands messages to email. Called inside the
  # transaction that creates the code or invite, so an email is queued exactly
  # when its code or invite exists.
  module Mailer
    module_function

    def sign_in_code(db, sign_in_id:, email:, code:)
      Jwallet::Mailer.enqueue(db, template: "team_sign_in_code", to: email, dedupe_key: "team_sign_in_code/#{sign_in_id}",
                                  secrets: { code: }, expires_at: Time.now + SignIn::CODE_TTL)
    end

    def invite(db, invite_id:, email:, organisation:, inviter:, role:, token:)
      Jwallet::Mailer.enqueue(db, template: "team_invite", to: email, dedupe_key: "team_invite/#{invite_id}",
                                  data: { organisation:, inviter:, role: }, secrets: { token: },
                                  expires_at: Time.now + Invites::TTL)
    end
  end
end
