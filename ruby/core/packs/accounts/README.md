# accounts

Access to the merchant dashboard, and the permissions of each role.

- **User**: a person, identified by an email address they proved they own with a one-time code.
- **Organisation**: the tenant. It owns one `TEST` and one `LIVE` row in `onboarding.merchants`. All money data
  belongs to a merchant, so the two modes never mix. Live keys and live sessions are refused unless core runs with
  `JWALLET_LIVE_MODE=1`.
- **Membership**: a user's role in an organisation. The permissions are in [the rules](../../../gems/jwallet-policy/README.md); in
  short:

| Role | Payments, refunds, disputes | API keys, webhooks | Business details | Team | Billing |
| --- | --- | --- | --- | --- | --- |
| Owner, Admin | yes | yes | yes | yes | yes |
| Developer | yes | yes | | | |
| Support | yes | | | | |
| Viewer | | | | | |
| Manager | at the till, and refunds of till sales | | | the till's staff and hours | |
| Cashier | takes payments at the till, no refunds | | | | |

Every member can read payments, balances and the team list, except a manager and a cashier, who have
the till (`till.sell`, and `location.run` for a manager) and no `business.view`. Only owners can make, change or remove owners, and an
organisation always keeps one.

A manager or cashier can be restricted to certain locations (`Accounts::Reach`, column `location_ids`). NULL means all locations
and an empty list means none. A closed location stays in the list, so its staff do not gain access to the others. Sessions and
profiles carry the list, edge_api passes it on as `within`, and the packs that own the data apply it.

Rules to know before changing this pack:

- `Accounts::Access` checks the rules in the same transaction as the change they allow.
- Secrets (codes, session tokens, invite tokens, API keys) are stored as hashes only.
- An invite is accepted by signing in with the invited address. The link alone grants no access.
- Changes call `Accounts::Audit.record!` in their transaction. Core has no right to update or delete audit rows.
