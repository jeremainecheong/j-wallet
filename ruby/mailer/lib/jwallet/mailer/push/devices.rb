# frozen_string_literal: true

module Jwallet
  module Mailer
    module Push
      # The browsers that said yes: integration.push_subscriptions.
      module Devices
        TABLE = Sequel[:integration][:push_subscriptions]
        # Somebody's phone, tablet, laptop and a few old ones.
        MAX = 10
        MAX_ENDPOINT = 1024
        # The push services of Chrome, Edge and Samsung, Safari, Firefox, and Windows. We post to
        # the address a browser hands us, so it must be one of these and never something of ours.
        SERVICES = %w[fcm.googleapis.com .push.apple.com .push.services.mozilla.com .notify.windows.com].freeze

        module_function

        # Turns notifications on for this browser, or changes them, in the caller's transaction. It now belongs to
        # this owner alone. Returns its id.
        def save(db, owner:, endpoint:, p256dh:, auth:, session_id: nil, show_details: false)
          Jwallet::Shared::Db.require_transaction!(db)
          audience = Push.audience!(owner)
          check!(endpoint, p256dh, auth)
          hash = digest(endpoint)
          columns = { owner:, session_id:, show_details:, last_seen_at: Sequel::CURRENT_TIMESTAMP,
                      sealed: Sequel.blob(Vault.seal({ endpoint:, p256dh:, auth: }, context: context(hash))) }
          # What was still on its way to the last person here is not for this one.
          db[TABLE].where(endpoint_hash: hash, audience:).exclude(owner:).delete
          id = db[TABLE].insert_conflict(target: %i[endpoint_hash audience], update: columns).returning(:id)
                        .insert(endpoint_hash: hash, audience:, **columns).first.fetch(:id)
          keep_newest(db, owner)
          id
        end

        # How this browser stands for its owner: {id:, show_details:} or nil. Asked when the app is opened, so a
        # browser left on by someone who no longer uses it here is let go.
        def seen(db, owner:, endpoint:, session_id: nil)
          audience = Push.audience!(owner)
          return if endpoint.to_s.empty?

          here = db[TABLE].where(endpoint_hash: digest(endpoint), audience:)
          here.exclude(owner:).delete
          here.returning(:id, :show_details).update({ last_seen_at: Sequel::CURRENT_TIMESTAMP, session_id: }.compact).first
        end

        # Knowing the address is enough: only the browser and we do, and it may be signing out.
        def remove(db, audience:, endpoint:) = db[TABLE].where(endpoint_hash: digest(endpoint), audience:).delete

        def remove_all(db, owner) = db[TABLE].where(owner:).delete

        def remove_sessions(db, session_ids) = db[TABLE].where(session_id: session_ids).delete

        # {"endpoint", "p256dh", "auth"} of a row.
        def open(row) = Vault.open(row[:sealed].to_s, context: context(row[:endpoint_hash]))

        def keep_newest(db, owner)
          old = db[TABLE].where(owner:).reverse(:last_seen_at).offset(MAX).select_map(:id)
          db[TABLE].where(id: old).delete unless old.empty?
        end

        def check!(endpoint, p256dh, auth)
          raise InvalidRequest, "endpoint is not a push service we know" unless service?(endpoint)
          raise InvalidRequest, "p256dh must be 65 bytes" unless bytes(p256dh) == 65
          raise InvalidRequest, "auth must be 16 bytes" unless bytes(auth) == 16
        end

        def service?(endpoint, services: SERVICES + ENV.fetch("PUSH_EXTRA_HOSTS", "").split(","))
          return false if endpoint.to_s.length > MAX_ENDPOINT

          uri = URI.parse(endpoint.to_s)
          uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.userinfo.nil? &&
            services.any? { it.start_with?(".") ? uri.host.end_with?(it) : uri.host == it }
        rescue URI::InvalidURIError
          false
        end

        def bytes(text) = text.to_s.tr("-_", "+/").unpack1("m").bytesize
        def digest(endpoint) = Sequel.blob(Digest::SHA256.digest(endpoint.to_s))
        def context(hash) = "push/#{hash.unpack1('H*')}"

        private_class_method :keep_newest, :check!, :bytes, :digest, :context
      end
    end
  end
end
