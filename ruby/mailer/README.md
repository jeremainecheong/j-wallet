# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/mail-dark.svg"><img src="../../docs/images/icons/mail-light.svg" width="26" alt=""></picture> mailer

Every email jwallet sends: sign-in codes, team invites, receipts, refunds, top-ups, transfers, money requests, payouts, disputes and
security notices. By default nothing leaves the machine: emails land in a demo inbox at `/inbox` in the web app.

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/mail-dark.svg"><img src="../../docs/images/mail-light.svg" width="100%" alt="How emails are queued. Core queues sign-in codes and invites in the same transaction as the related change. Receipts and other payment emails come from Kafka through the consumer. Both write a row to integration.emails, which bin/sender claims and sends to the demo inbox, Resend or SMTP."></picture>

## Sending an email

Call it inside the transaction that makes the change, so the email exists exactly when the change does:

```ruby
Jwallet::Mailer.enqueue(db, template: "team_invite", to: email, dedupe_key: "team_invite/#{invite_id}",
                            data: { organisation:, inviter:, role: }, secrets: { token: }, expires_at:)
```

- `dedupe_key` names the email. Queueing the same key again does nothing.
- `owner` (`"buyer:<id>"` or `"merchant:<id>"`) applies that person's choices to categories they can turn off.
- `secrets` (codes, tokens) are encrypted with `MAIL_SECRETS_KEY` while the email waits and erased afterwards.
- After `expires_at` the email is dropped: a late code helps nobody.

Emails about money are not queued by core. The consumer (`Notifications`) reads outbox events and looks up the rest.

## No duplicates, nothing lost

| When | What happens |
| --- | --- |
| The same event or request arrives twice | One row per `dedupe_key`, so one email |
| Two senders run | A row is claimed by one, with a lease; a sender that lost its lease cannot record an outcome |
| The provider says no for now | Retried with backoff for up to 3 days |
| The provider refuses the address | `FAILED`, not retried. `bin/mail retry ID` after fixing the cause |
| A timeout or crash leaves the outcome unknown | Retried only while the provider still recognises the email's idempotency key (Resend: 23 hours). SMTP has no such key, so it is not sent again |

## Notifications on phones

The same consumer and sender also tell people about money on the devices where they turned that on (`lib/jwallet/mailer/push`).
Events become rows in `integration.push_messages`, one per event and device, and `bin/sender` hands them to the push service
the browser named.

- Nothing to set up: the key pair comes from `MAIL_SECRETS_KEY`. A new `MAIL_SECRETS_KEY` means every device has to turn
  notifications on again; the app does it by itself the next time it is opened. The sender needs to reach the internet on port 443.
- A notification says what happened and never how much or who, unless that device's owner asked for it.
- Addresses and keys of devices are encrypted. We only send to the push services in `Push::Devices`; tests add theirs with
  `PUSH_EXTRA_HOSTS`.
- A device the push service no longer knows is forgotten. A notification may very rarely arrive twice, and then replaces itself.
- On a team, `Push::Notifications::ROLES` says who hears about what.

## Using a real provider

Set these on core, the consumer and the sender, then restart them. No code changes.

| Variable | |
| --- | --- |
| `MAIL_PROVIDER` | `resend` or `smtp` (Amazon SES, Mailpit, any other server) |
| `RESEND_API_KEY` / `SMTP_URL` | For the provider you picked; `smtps://user:password@host:465` |
| `MAIL_FROM` | An address on a domain verified with the provider |
| `MAIL_ALLOWED_RECIPIENTS` | Who may be mailed: addresses, `@domains`, or `*`. Empty means nobody |
| `MAIL_SECRETS_KEY` | A long random string, the same everywhere |
| `WEB_BASE_URL` | Where links and images in emails point |

Turn off `JWALLET_DEMO_INBOX` and `JWALLET_SHOW_SIGN_IN_CODES` at the same time.

Resend is the suggested first choice: its idempotency keys close the unknown-outcome gap. Bounces and complaints are
not fed back yet; add the provider's webhook before mailing strangers.

## Changing or adding a template

Templates are in `lib/jwallet/mailer/templates`, their categories in `categories.rb`, sample data in `samples.rb`. Preview:

```sh
bundle exec bin/mail preview tmp/preview   # every template as HTML and text
```

## Running

```sh
make up migrate changefeeds                 # from the repo root
export MAIL_SECRETS_KEY=local-only-not-a-secret-0123456789abcdef
export DATABASE_URL=postgresql://mailer@localhost:26257/jwallet?sslmode=disable
bundle exec karafka server                  # events to queued emails
bundle exec bin/sender                      # queued emails to the provider
bundle exec bin/mail stats
ADMIN_DATABASE_URL=postgresql://root@localhost:26257/jwallet?sslmode=disable bundle exec rspec
```
