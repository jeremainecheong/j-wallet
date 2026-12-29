# frozen_string_literal: true

module Support
  # Names, addresses and whether something is stopped, for a list of
  # customers. Ids that belong to nobody are left out.
  class Directory
    BUYERS_SQL = <<~SQL
      SELECT ids.id, a.email, p.first_name, p.last_name,
             EXISTS (SELECT 1 FROM identity.buyer_restrictions AS r WHERE r.buyer_id = ids.id AND r.lifted_at IS NULL) AS stopped
        FROM unnest(string_to_array(:ids, ' ')::UUID[]) AS ids (id)
        LEFT JOIN identity.buyer_accounts AS a ON a.buyer_id = ids.id
        LEFT JOIN identity.buyer_profiles AS p ON p.buyer_id = ids.id
       WHERE a.buyer_id IS NOT NULL OR p.buyer_id IS NOT NULL
          OR EXISTS (SELECT 1 FROM wallet.wallets AS w WHERE w.owner_id = ids.id)
    SQL

    # A shop's address is its first owner's, or else what it gave when it applied.
    MERCHANTS_SQL = <<~SQL
      SELECT m.id, m.name, m.mode, COALESCE(owners.email, e.support_email) AS email,
             EXISTS (SELECT 1 FROM onboarding.restrictions AS r WHERE r.merchant_id = m.id AND r.lifted_at IS NULL) AS stopped
        FROM onboarding.merchants AS m
        LEFT JOIN onboarding.legal_entities AS e ON e.merchant_id = m.id
        LEFT JOIN (
          SELECT DISTINCT ON (o.id) o.id, u.email FROM onboarding.merchants AS o
           INNER LOOKUP JOIN accounts.memberships AS s ON s.organisation_id = o.organisation_id AND s.role = 'OWNER'
           INNER LOOKUP JOIN accounts.users AS u ON u.id = s.user_id
           WHERE o.id IN :ids ORDER BY o.id, s.created_at
        ) AS owners ON owners.id = m.id
       WHERE m.id IN :ids
    SQL

    def initialize(db)
      @db = db
    end

    # {id => {name:, email:, mode:, stopped:}}
    def buyers(ids)
      return {} if ids.empty?

      @db.fetch(BUYERS_SQL, ids: ids.join(" ")).to_h do |row|
        [row[:id], { name: buyer_name(row[:id], row), email: row[:email].to_s, mode: "", stopped: row[:stopped] }]
      end
    end

    def merchants(ids)
      return {} if ids.empty?

      @db.fetch(MERCHANTS_SQL, ids:).to_h { [it[:id], it.slice(:name, :mode, :stopped).merge(email: it[:email].to_s)] }
    end

    private

    # A name whose key is gone is missing here, not a failed search.
    def buyer_name(id, row)
      Names.read("buyer_profiles", id, row)
    end
  end
end
