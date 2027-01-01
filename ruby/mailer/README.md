# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/mail-dark.svg"><img src="../../docs/images/icons/mail-light.svg" width="26" alt=""></picture> mailer

Every email jwallet sends: sign-in codes, team invites, receipts, refunds, top-ups, transfers, money requests, payouts, disputes
and security notices. By default no email leaves the machine: emails go to a demo inbox at `/inbox` in the web app.

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/mail-dark.svg"><img src="../../docs/images/mail-light.svg" width="100%" alt="How emails are queued. Core queues sign-in codes and invites in the same transaction as the related change. Receipts and other payment emails come from Kafka through the consumer. Both write a row to integration.emails, which bin/sender claims and sends to the demo inbox, Resend or SMTP."></picture>

## Sending an email

Call it inside the transaction that makes the change, so that the email is queued only if the change commits:

```ruby
Jwallet::Mailer.enqueue(db, template: "team_invite", to: email, dedupe_key: "team_invite/#{invite_id}",
                            data: { organisation:, inviter:, role: }, secrets: { token: }, expires_at:)
```

- `dedupe_key` identifies the email. Queueing the same key again does nothing.
- `owner` (`"buyer:<id>"` or `"merchant:<id>"`) applies that recipient's preferences for optional categories.
- `secrets` (codes, tokens) are encrypted with `MAIL_SECRETS_KEY` while the email waits and erased afterwards.
- After `expires_at` the email is dropped, because an expired code is useless.

Emails about money are not queued by core. The consumer (`Notifications`) reads outbox events and looks up the other details.

## Delivery guarantees

| When | What happens |
| --- | --- |
| The same event or request arrives twice | One row per `dedupe_key`, so one email |
| Two senders run | A row is claimed by one, with a lease; a sender that lost its lease cannot record an outcome |
| The provider refuses temporarily | Retried with backoff for up to 3 days |
| The provider rejects the address | `FAILED`, not retried. `bin/mail retry ID` after fixing the cause |
| A timeout or crash leaves the outcome unknown | Retried only while the provider still recognises the email's idempotency key (Resend: 23 hours). SMTP has no such key, so it is not sent again |

## Push notifications

The same consumer and sender also send push notifications about money to devices that have them turned on
(`lib/jwallet/mailer/push`). Events become rows in `integration.push_messages`, one per event and device, and `bin/sender`
delivers them to the browser's push service.

- No setup is needed: the key pair is derived from `MAIL_SECRETS_KEY`. After a change of `MAIL_SECRETS_KEY` every device has to
  register again, which the app does automatically the next time it is opened. The sender needs outbound internet access on port
  443.
- A notification does not include amounts or names unless that device's owner turned this on.
- Device addresses and keys are encrypted. Notifications are sent only to the push services in `Push::Devices`; tests add theirs
  with `PUSH_EXTRA_HOSTS`.
- A device that the push service no longer recognises is deleted. A notification may very rarely arrive twice; the second replaces
  the first.
- For teams, `Push::Notifications::ROLES` defines which roles receive which notifications.

## Using a real provider

Set these on core, the consumer and the sender, then restart them. No code changes.

| Variable | |
| --- | --- |
| `MAIL_PROVIDER` | `resend` or `smtp` (Amazon SES, Mailpit, any other server) |
| `RESEND_API_KEY` / `SMTP_URL` | For the provider you picked; `smtps://user:password@host:465` |
| `MAIL_FROM` | An address on a domain verified with the provider |
| `MAIL_ALLOWED_RECIPIENTS` | Allowed recipients: addresses, `@domains`, or `*`. Empty means nobody |
| `MAIL_SECRETS_KEY` | A long random string, the same on all three |
| `WEB_BASE_URL` | Where links and images in emails point |

Turn off `JWALLET_DEMO_INBOX` and `JWALLET_SHOW_SIGN_IN_CODES` at the same time.

Resend is the suggested first choice: its idempotency keys make retries safe after an unknown outcome. Bounces and complaints are
not processed yet; add the provider's webhook before emailing the public.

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
