# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/store-dark.svg"><img src="../../docs/images/icons/store-light.svg" width="26" alt=""></picture> jwallet for WooCommerce

[`jwallet-for-woocommerce`](jwallet-for-woocommerce) is the plugin as it is installed: PHP and two small scripts, no
build step and no dependencies. Merchants download it from Website in the dashboard; their guide is `/docs/woocommerce`.
It is not listed in any plugin directory.

    node web/scripts/woocommerce-zip.mjs     # after every change: repacks the download (a web test fails until you do)
    make test-woocommerce                    # needs Docker and a running `make demo`

`test/shop.sh up` starts a temporary shop on http://127.0.0.1:8088 with the plugin mounted, so edits take effect at once.
`test/plugin_test.php` runs inside that WordPress against a mock of jwallet that loses answers, repeats messages and returns false
data. `web/e2e/woocommerce.spec.ts` buys and refunds in a browser against the real jwallet.

## Invariants

- An order is paid when `GET /v1/orders/{id}`, asked by the shop's own server, says `completed` with the order's exact amount and
  currency. The browser's event, the return address and the webhook only trigger that request.
- A discount code used at our checkout lowers what is paid. When it explains the whole difference it becomes a line on the
  WooCommerce order; otherwise the order goes on hold.
- Every payment notification (webhook, the buyer's return, the check before an unpaid order is cancelled) goes through
  `JWallet_Payments::settle`, one at a time per order. It is idempotent.
- Creating an order and refunding use an `Idempotency-Key` that stays the same until jwallet returns a definite answer.
- An order keeps the mode (test or live) it was created in, for refunds and messages, whatever the shop's current setting is.
- Refunds made in the jwallet dashboard are recorded by comparing totals, so a repeated message adds nothing.
- Keys never appear in a page, a log or an order note.
- Amounts are in cents. `JWallet_Payments::CURRENCIES` lists the supported currencies.
