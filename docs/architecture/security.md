# Security

Who may do what, where that is decided, and what is left open on purpose.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/trust-dark.svg"><img src="../images/trust-light.svg" width="100%" alt="Trust boundaries. From the internet, customers prove themselves with an emailed code or a passkey, shops&#x27; teams with a code and a role, staff with a password and an authenticator code, a shop&#x27;s server with an API key, and Stripe with a signature. Only web, edge_api and the webhook receiver can be reached. Behind them, every service has its own token for core with a list of calls it may make, and its own database user. Python may only read the ledger. Personal names and secrets are encrypted with keys kept outside the database; card numbers stay at Stripe."></picture>

| Who | How they prove it | Decided in |
|---|---|---|
| Buyer | Six-digit email code or a passkey, then an httpOnly, SameSite=Strict cookie read only by the web server | `web/app/graphql/route.ts`, `ruby/edge_api/app/lib/buyer_sessions.rb` |
| Merchant's server | API key (stored as a hash) | `ruby/edge_api/app/controllers/v1/base_controller.rb` |
| Merchant's team | Email code, then a role in the organisation | [The rules](../permissions.md), in `ruby/gems/jwallet-policy` |
| Ops staff | Email, password and authenticator code; sessions and refusals go to an append-only audit log | `ruby/core/packs/operators`, `ruby/core/packs/audit`; by role in [the rules](../permissions.md) |
| Our own services calling core | One token per service, each with a list of allowed calls | `ruby/core/lib/jwallet/core/caller_permissions.rb` |
| Our own services calling each other, on Kubernetes | A certificate for their name, from the mesh ([ADR 0030](0030-services-prove-who-they-are.md)) | `deploy/k8s/components/mesh/access.yaml` |
| Our own services using the database, on Kubernetes | A user and password for this one pod, from Vault, for an hour ([ADR 0039](0039-database-logins-that-expire.md)) | `deploy/k8s/components/vault/logins.txt` |
| Stripe | Signed webhooks | `ruby/stripe_bridge/lib/jwallet/stripe_bridge/webhook_app.rb` |

- **Roles.** What each role may do is written in one place, in Cedar, and asked by every service ([ADR 0033](0033-who-may-do-what-is-in-one-place.md)). What no rule
  permits is refused, and so is everybody when a rule cannot be read or an action has none. A test tries every endpoint of a shop's team with every role.
- **Limits.** Per merchant key, per email address for codes, and per network address (`ruby/edge_api/app/lib/address_limits.rb`).
  Sign-in codes are counted by people mailed who have not typed the code back: 8 for a browser, 30 for a network, 150 a day for a network
  (`sign_in_code_limits.rb`). So a cafe full of people joining is served, and nobody can mail a long list of strangers.
- **Fraud.** Core scores every payment, top-up, transfer and payout first ([ADR 0016](0016-fraud-checks.md)). It learns where a person is
  only as keyed hashes (`ruby/edge_api/app/lib/request_origin.rb`), and believes a browser id only from our own web server. Buyers are
  mailed when their account is opened in a browser it was never used in.
- **Between services.** On Kubernetes every connection is encrypted and each service is called only by those on its list; the rest is
  refused and pages somebody. `make mesh-drill` tries all of them and listens in.
- **Database logins.** On Kubernetes no password to the database is kept anywhere: Vault makes one for each pod, which replaces it every half hour, and
  CockroachDB drops the user after an hour. `deploy/k8s/scripts/vault.sh cut core` ends all of a service's logins at once. `make login-drill` forges, guesses
  and steals them.
- **Pages.** The content policy and other headers are in `web/next.config.ts`.
- **Stored data.** Names, authenticator secrets and webhook secrets are encrypted with keys kept outside the
  database (`ruby/gems/jwallet-shared/lib/jwallet/shared/field_cipher.rb`). To rotate, put a new key in front,
  restart, then run `ruby/core/bin/encrypt-fields`. Each service gets only the secrets it needs
  (`deploy/k8s/scripts/secrets.sh`). Card numbers and identity documents stay at Stripe.
- **Finding someone by an encrypted name.** Beside each name core keeps a keyed fingerprint (HMAC) of every whole word in
  it, and looks those up (`ruby/gems/jwallet-shared/lib/jwallet/shared/name_index.rb`). Without the key they say only
  that two people share a word of their name. Parts of a word cannot be searched, on purpose: fingerprints of parts would
  give the name away. The key comes from the field key, so rotating one rotates the other.
- **What support staff can do.** Core's `SupportService` takes the operator's session, not the console's word for who is
  asking, and decides by role (`ruby/core/packs/support`, with [the rules](../permissions.md)). VIEWER sees shortened names and addresses and changes nothing;
  OPERATOR and ADMIN see all of it, and can stop and allow what a customer does. Every search, customer opened, change and
  refused change is in the audit log: who was shown, never what was typed. A search travels in the body of a request, so
  names and addresses stay out of URLs and access logs.
- **Shared devices.** Nothing private is kept in the browser's page cache. The last balance is kept only by the app on a home screen,
  tied to one sign-in, and goes when that sign-in ends (`web/lib/app/lastBalance.ts`).
- **Passkeys.** Only the public half is stored (`ruby/core/packs/identity/app/public/passkeys.rb`). Each must check the person, each
  challenge works once, and adding or removing one is mailed. A session made with one lasts 30 days but locks after five minutes
  without a request; edge_api enforces that (`buyer_sessions.rb`), and such sessions stay locked when Redis is down.
- **Notifications.** They carry no amount, name or email unless that device's owner asks for it, and are encrypted for the device, so the
  push service cannot read them. Signing out, on the device or everywhere, ends them (`ruby/mailer/lib/jwallet/mailer/push`). We send
  only to the browsers' own push services, so an address someone makes up cannot reach our network.
- **Scanned codes.** The scanner opens only known links on our own address (`web/lib/scan.ts`).
- **Outgoing webhooks.** Only public https addresses, checked after the name is resolved
  (`ruby/webhook_dispatcher/lib/jwallet/webhook_dispatcher/url_guard.rb`).
- **Scans.** `make security` checks every locked dependency and all of git history.

- **A person's own data.** Buyers download everything we hold and delete their account, each with a fresh emailed code
  (`ruby/core/packs/personal_data`). Deletion waits two weeks and until no money is open. It removes the person and keeps the
  payments. Who it was stays encrypted for five years; only ADMIN can look, with a reason, on record. What is too old is removed
  daily by `config/retention.yml`, which the public privacy page repeats. `core/spec/personal_data_columns_spec.rb` fails when
  a migration adds a column that can name a buyer and nobody decided what deletion does to it.

- **The past.** Every journal is hashed into a signed log that can only grow, so that somebody with full rights on the database cannot rewrite the
  books without it showing to anyone who looked before ([ADR 0023](0023-the-books-are-sealed.md)). The signing key is given to one process
  that serves nobody (`core-ledger-log`). `make tamper-drill` attacks it.

## Known limits

- Someone who knows a buyer's email can use up that address's sign-in codes for 15 minutes.
- Somebody on a shop's Wi-Fi who clears the browser again and again can use up its 30 unanswered codes, and new people there cannot join for
  up to 15 minutes.
- Emails are readable in the database, because accounts are found by them.
- Clearing the browser makes it look new to fraud checks, so somebody careful can shed what one browser did. The rules on cards, accounts and
  shops still hold.
- Pages are built ahead of time, so the content policy has to allow inline scripts. Sessions are out of scripts' reach.
- Under Docker Compose, which the live demo uses, calls between services are not encrypted and the database asks for no password. All of it stays
  inside one machine.
- Whoever can read the Secrets of the Kubernetes namespace can open Vault, and has Temporal's Postgres password and the tokens for core, which do not
  expire by themselves.
- Whoever takes over a Kubernetes machine has the names of every service on it.
- Team members and shop owners cannot delete themselves; an owner removes a team member, and a shop's records stay.
- The [data lake](0040-a-lake-for-all-of-history.md) never has names or contact details of people. The ids of a deleted buyer go with the next load, and the old files that
  had them three days later.
- Deleting a buyer also deletes them at Stripe as a customer, but Stripe keeps identity documents by its own rules.
- Whoever takes both the database and the log's signing key can sign a new past. Devices that saw the old one notice; the nightly check does not.
- The outbox and the audit log are never cleaned. They name people only by id.
