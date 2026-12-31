# frozen_string_literal: true

module Jwallet
  module Mailer
    # Who to write to about a buyer or a merchant.
    module Contacts
      TEAM = <<~SQL
        SELECT u.email FROM onboarding.merchants m
          JOIN accounts.memberships ms ON ms.organisation_id = m.organisation_id
          JOIN accounts.users u ON u.id = ms.user_id
         WHERE m.id = ? AND ms.role IN ?
         ORDER BY u.email
      SQL

      module_function

      # nil for sandbox guests, who have no address.
      def buyer_email(db, buyer_id)
        buyer_id && db[Sequel[:identity][:buyer_accounts]].where(buyer_id:).get(:email)
      end

      # The shop's owners and admins; without a team, the person who opened it,
      # else its support address. Empty before the merchant has applied.
      def merchant_emails(db, merchant_id)
        team = db.fetch(TEAM, merchant_id, Jwallet::Policy.team_roles_that_may("hear.by_email")).select_map(:email)
        return team unless team.empty?

        representative = db[Sequel[:onboarding][:people]].where(merchant_id:, relationship: "representative").select_map(:email)
        return representative.map(&:downcase).uniq unless representative.empty?

        db[Sequel[:onboarding][:legal_entities]].where(merchant_id:).select_map(:support_email).map(&:downcase)
      end
    end
  end
end
