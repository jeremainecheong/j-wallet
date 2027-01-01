# Security

Authentication, permissions, data protection and known limits.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/trust-dark.svg"><img src="../images/trust-light.svg" width="100%" alt="Trust boundaries. From the internet, customers prove themselves with an emailed code or a passkey, shops&#x27; teams with a code and a role, staff with a password and an authenticator code, a shop&#x27;s server with an API key, and Stripe with a signature. Only web, edge_api and the webhook receiver can be reached. Behind them, every service has its own token for core with a list of calls it may make, and its own database user. Python may only read the ledger. Personal names and secrets are encrypted with keys kept outside the database; card numbers stay at Stripe."></picture>

| Identity | Authentication | Code |
|---|---|---|
| Customer | Six-digit email code or a passkey, then an httpOnly, SameSite=Strict cookie read only by the web server | `web/app/graphql/route.ts`, `ruby/edge_api/app/lib/buyer_sessions.rb` |
| Shop's server | API key (stored as a hash) | `ruby/edge_api/app/controllers/v1/base_controller.rb` |
| Shop's team | Email code, then a role in the organisation | [The rules](../permissions.md), in `ruby/gems/jwallet-policy` |
| Operations staff | Email, password and authenticator code; sessions and denied requests go to an append-only audit log | `ruby/core/packs/operators`, `ruby/core/packs/audit`; by role in [the rules](../permissions.md) |
| Services calling `core` | One token per service, each with an allow list of calls | `ruby/core/lib/jwallet/core/caller_permissions.rb` |
| Services calling each other, on Kubernetes | Mutual TLS certificate from the service mesh ([ADR 0030](0030-services-prove-who-they-are.md)) | `deploy/k8s/components/mesh/access.yaml` |
| Services using the database, on Kubernetes | One-hour credentials per pod, from Vault ([ADR 0039](0039-database-logins-that-expire.md)) | `deploy/k8s/components/vault/logins.txt` |
| Stripe | Signed webhooks | `ruby/stripe_bridge/lib/jwallet/stripe_bridge/webhook_app.rb` |

- **Permissions.** Permissions for every role are defined centrally in Cedar and checked by every service ([0033](0033-who-may-do-what-is-in-one-place.md)). Access is denied by default,
  including when a policy cannot be read or an action has none. A test calls every endpoint of a shop's team with every role.
- **Rate limits.** Per API key, per email address for sign-in codes, and per network address (`ruby/edge_api/app/lib/address_limits.rb`).
  Unused sign-in codes are limited to 8 recipients per browser, 30 per network and 150 per network per day
  (`sign_in_code_limits.rb`). This allows many people to join from one shop, but prevents mass emails.
- **Fraud.** `core` scores every payment, top-up, transfer and payout before money moves ([0016](0016-fraud-checks.md)). Locations are only stored as
  keyed hashes (`ruby/edge_api/app/lib/request_origin.rb`), and browser IDs are only accepted from our own web server. Customers get
  an email when their account is used from a new browser.
- **Service-to-service traffic.** On Kubernetes, every connection is encrypted and restricted by an allow list. Other connections are
  rejected and raise an alert. `make mesh-drill` tests every connection and verifies the encryption.
- **Database credentials.** On Kubernetes, no database password is stored. Vault creates credentials for each pod, which renews them every half hour, and
  CockroachDB removes the user after an hour. `deploy/k8s/scripts/vault.sh cut core` revokes all credentials of a service. `make login-drill` tests forged, guessed
  and stolen credentials.
- **HTTP headers.** The content security policy and other headers are set in `web/next.config.ts`.
- **Encryption at rest.** Names, authenticator secrets and webhook secrets are encrypted with keys kept outside the
  database (`ruby/gems/jwallet-shared/lib/jwallet/shared/field_cipher.rb`). To rotate keys, add the new key first in the list,
  restart, then run `ruby/core/bin/encrypt-fields`. Each service gets only the secrets it needs
  (`deploy/k8s/scripts/secrets.sh`). Card numbers and identity documents stay at Stripe.
- **Search on encrypted names.** `core` stores a keyed fingerprint (HMAC) of every whole word in a
  name and searches those (`ruby/gems/jwallet-shared/lib/jwallet/shared/name_index.rb`). Without the key, they only reveal
  that two people share a word in their names. Partial-word search is intentionally not supported, because fingerprints of fragments would
  reveal the name. The key is derived from the field key, so both rotate together.
- **Support access.** `SupportService` in `core` verifies the operator's session itself instead of trusting the
  console. Access depends on the role (`ruby/core/packs/support`, with [the rules](../permissions.md)). VIEWER has read-only access with masked names and addresses.
  OPERATOR and ADMIN see full details and can restrict customer actions. Every search, profile view, change and
  denied change is in the audit log, which records the profiles shown but not the search terms. Searches are sent in the request body, which
  keeps names and addresses out of URLs and access logs.
- **Shared devices.** No private data is kept in the browser's page cache. Only the installed app stores the last balance,
  tied to one session and deleted when it ends (`web/lib/app/lastBalance.ts`).
- **Passkeys.** Only the public key is stored (`ruby/core/packs/identity/app/public/passkeys.rb`). User verification is required, each
  challenge works once, and adding or removing a passkey sends an email. Passkey sessions last 30 days but lock after five minutes
  of inactivity. `edge_api` enforces this (`buyer_sessions.rb`), and sessions stay locked if Redis is down.
- **Notifications.** They contain no amount, name or email unless the user opts in, and are encrypted end to end, so the
  push service cannot read them. Signing out ends them (`ruby/mailer/lib/jwallet/mailer/push`). They are only sent
  to browsers' official push services, which prevents requests to internal addresses.
- **QR codes.** The scanner only opens known links on our own domain (`web/lib/scan.ts`).
- **Outgoing webhooks.** Only public HTTPS addresses are allowed, checked after DNS resolution
  (`ruby/webhook_dispatcher/lib/jwallet/webhook_dispatcher/url_guard.rb`).
- **Scans.** `make security` scans all locked dependencies and the full git history.
- **Personal data.** Customers can export their data and delete their account, each confirmed with a new emailed code
  (`ruby/core/packs/personal_data`). Deletion takes effect after two weeks, or later if transactions are still open. It removes personal data but keeps the
  payments. The identity is kept encrypted for five years. Only an ADMIN can access it, with a reason, and the access is logged. Expired data is deleted
  daily according to `config/retention.yml`, which the public privacy page reflects. `core/spec/personal_data_columns_spec.rb` fails if
  a migration adds an identifying column without defining how deletion handles it.
- **Tamper-evident ledger.** Every journal is hashed into a signed, append-only log. Even with full database access, nobody can rewrite the
  ledger without detection by anyone who verified it before ([0023](0023-the-books-are-sealed.md)). Only one process holds the signing key, and it
  accepts no requests (`core-ledger-log`). `make tamper-drill` tests it.

## Service mesh and database credentials

Every service has its own certificate and accepts calls only from services on its allow list.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/mesh-dark.svg"><img src="../images/mesh-light.svg" width="100%" alt="The service mesh on Kubernetes. Every service has a name that a certificate proves. Istio&#x27;s ztunnel, one small proxy per machine, encrypts every connection between them: Traefik to web, web to edge_api, edge_api to core, core to CockroachDB, and the same for Kafka, Redis and Temporal. Istiod gives out the certificates and the list of who may call whom. A pod that is not on the list for a service is refused, and so is a connection without a certificate. Of 1,353 connections tried, the 90 allowed ones worked and 1,263 were refused."></picture>

Database credentials last an hour and are renewed without interrupting payments. After we killed Vault and revoked every credential of `core`, all 948 requests still succeeded on the first try.

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/logins-dark.svg"><img src="../images/logins-light.svg" width="100%" alt="How a service gets into the database on Kubernetes. 1: Kubernetes gives each pod a token that says which service it is. 2: the pod shows it to Vault. 3: Vault asks Kubernetes whether the token is real. 4: Vault makes a user in CockroachDB for this pod alone, with the rights of the service&#x27;s role, and gives the pod its password. 5: the pod connects with it. After half an hour the pod does the same again while people pay, and after an hour CockroachDB drops the first user. An old or guessed password is refused."></picture>

## Known limits

- Someone who knows a buyer's email can use up that address's sign-in codes for 15 minutes.
- Someone on a shop's Wi-Fi who repeatedly clears the browser can use up the network's 30 unused codes, which blocks new sign-ups there for
  up to 15 minutes.
- Email addresses are not encrypted in the database, because accounts are looked up by them.
- A cleared browser looks new to the fraud checks, so an attacker can hide its history. The rules for cards, accounts and
  shops still apply.
- Pages are pre-rendered, so the content security policy has to allow inline scripts. Scripts cannot access sessions.
- Under Docker Compose, which the live demo uses, traffic between services is not encrypted and the database has no password. All of it stays
  on one machine.
- Anyone who can read the Secrets of the Kubernetes namespace can unseal Vault, and has Temporal's Postgres password and the tokens for `core`, which do not
  expire.
- Anyone who compromises a Kubernetes node can impersonate every service on it.
- Team members and shop owners cannot delete their own accounts. Owners can remove team members, and a shop's records are kept.
- The [data lake](0040-a-lake-for-all-of-history.md) never contains names or contact details. The IDs of a deleted customer are removed with the next load, and the old files
  three days later.
- Deleting a customer also deletes them at Stripe, but Stripe keeps identity documents according to its own policy.
- An attacker with both the database and the log's signing key can sign a rewritten history. Devices that verified the old one would detect it, but the nightly check would not.
- The outbox and the audit log are never purged. They refer to people only by ID.
