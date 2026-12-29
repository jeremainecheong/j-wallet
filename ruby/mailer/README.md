# mailer

Every email jwallet sends: sign-in codes, team invites, receipts, refunds, top-ups, transfers, money requests, payouts, disputes and
security notices. By default nothing leaves the machine: emails land in a demo inbox at `/inbox` in the web app.

```
core txn ── Mailer.enqueue ─────────────────────────────┐
core txn ──> outbox ──changefeed──> Kafka ──> consumer ─┤
                                                        v
                                               integration.emails
                                                        │ claim with SKIP LOCKED + lease, codes first
                                                   bin/sender
                                                        │
                                    inbox (default) · resend · smtp
```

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
