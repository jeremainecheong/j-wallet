# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/store-dark.svg"><img src="../../docs/images/icons/store-light.svg" width="26" alt=""></picture> jwallet for WooCommerce

[`jwallet-for-woocommerce`](jwallet-for-woocommerce) is the plugin as it is installed: PHP and two small scripts, no
build step and no dependencies. Merchants download it from Website in the dashboard; their guide is `/docs/woocommerce`.
It is not listed in any plugin directory.

    node web/scripts/woocommerce-zip.mjs     # after every change: repacks the download (a web test fails until you do)
    make test-woocommerce                    # needs Docker and a running `make demo`

`test/shop.sh up` starts a throwaway shop on http://127.0.0.1:8088 with the plugin mounted, so an edit is live at once.
`test/plugin_test.php` runs inside that WordPress against a pretend jwallet that loses answers, repeats messages and lies.
`web/e2e/woocommerce.spec.ts` buys and refunds in a browser, through the real thing.

## Rules it keeps

- An order is paid when `GET /v1/orders/{id}`, asked by the shop's own server, says `completed` with the order's exact amount
  and currency. The browser's event, the return address and the webhook only say when to ask.
- A discount code used at our checkout lowers what is paid. When it explains the whole difference it becomes a line on the
  WooCommerce order; otherwise the order goes on hold.
- Every way of hearing about a payment (webhook, the buyer's return, the check before an unpaid order is cancelled) goes
  through `JWallet_Payments::settle`, one at a time per order. It can run any number of times.
- Creating an order and refunding use an `Idempotency-Key` that stays the same until jwallet has given a clear answer.
- An order stays with the mode (test or live) it was made in, for refunds and messages, whatever the shop's setting is now.
- Refunds made in the jwallet dashboard are written down by comparing totals, so a message that comes twice adds nothing.
- Keys never go back into a page, a log or an order note.
- Amounts are in cents. `JWallet_Payments::CURRENCIES` lists what can be taken.
