# frozen_string_literal: true

module Risk
  # Everything a check knows. rows: { buyer:, recipient:, address:, device:,
  # sale:, shop: } => [Past], newest first. live: what Findings say of it.
  Picture = Data.define(:rows, :account_opened_at, :recipient_opened_at, :shop_opened_at, :device_seen_at, :first_device_at,
                        :sent_before, :declined_before, :entries, :strictness, :guest_limit, :live) do
    def self.empty
      new(rows: Hash.new { [] }, account_opened_at: nil, recipient_opened_at: nil, shop_opened_at: nil, device_seen_at: nil,
          first_device_at: nil, sent_before: false, declined_before: false, entries: [], strictness: "STANDARD",
          guest_limit: nil, live: {})
    end
  end
end
