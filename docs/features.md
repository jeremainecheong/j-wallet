# <picture><source media="(prefers-color-scheme: dark)" srcset="images/icons/store-dark.svg"><img src="images/icons/store-light.svg" width="26" alt=""></picture> Features

<picture><source media="(prefers-color-scheme: dark)" srcset="images/features-dark.svg"><img src="images/features-light.svg" width="100%" alt="The features of jwallet in eight groups: paying, regulars, at the counter, selling online, billing, money, for customers, and for developers and for running it. docs/features.md lists them all with links."></picture>

Every feature in jwallet, with links to the code. In [`core`](../ruby/core/packs), each module has its own folder and a public interface.

## Payments

| | What it does | Code |
| --- | --- | --- |
| **Scan to pay** | Customers scan a code at the till or on a poster to pay, and earn stamps instantly | [`wallet`](../ruby/core/packs/wallet) |
| **Wallet and card payments** | Pay by balance, by card, or split between both | [`funding`](../ruby/core/packs/funding) |
| **Guest checkout** | Pay by card through a payment link or online store, without an account | [`orders`](../ruby/core/packs/orders) |
| **Transfers** | Send or request money by email, and split bills with friends | [`requests`](../ruby/core/packs/requests) |
| **Top-ups** | From a card or bank account, manually or automatically when the balance is low | [`funding`](../ruby/core/packs/funding) |
| **Scheduled payments** | One-off, weekly or monthly transfers | [`schedules`](../ruby/core/packs/schedules) |
| **Refunds** | Full or partial. Rewards, tax and prepaid money are returned proportionally | [`payments`](../ruby/core/packs/payments) |

## Loyalty

| | What it does | Code |
| --- | --- | --- |
| **Stamp cards and cash back** | Earned on every payment method and stored as money in the ledger | [`rewards`](../ruby/core/packs/rewards) |
| **Prepaid deals** | "Pay $50, get $55", or ten for the price of nine | [`deals`](../ruby/core/packs/deals) |
| **Gift cards** | Sold online or at the till, and redeemable by anyone with the code | [`gift_cards`](../ruby/core/packs/gift_cards) |
| **Discount codes** | With usage limits, validity dates and minimum spend | [`orders`](../ruby/core/packs/orders) |
| **Customers and campaigns** | Repeat visits, lapsed customers, notes, and messages to customers who opted in | [`customers`](../ruby/core/packs/customers) |

## Till

| | What it does | Code |
| --- | --- | --- |
| **Till** | Items with options, custom amounts, tips and tax | [`till`](../ruby/core/packs/till) |
| **Staff** | PINs, roles, working hours and tip sharing | [`staff`](../ruby/core/packs/staff) |
| **Multiple locations** | Separate tills, opening hours and reports for each location | [`locations`](../ruby/core/packs/locations) |
| **End-of-day closing** | Totals for each till since its last closing | [`till`](../ruby/core/packs/till) |

## Online sales

| | What it does | Code |
| --- | --- | --- |
| **Online store** | A storefront for each shop, with order ahead and pickup times | [`store`](../ruby/core/packs/store) |
| **Items and stock** | One product list for the store and the till | [`catalog`](../ruby/core/packs/catalog) |
| **Payment links and posters** | Payment by link or printed QR code | [`orders`](../ruby/core/packs/orders) |
| **Pay button and WooCommerce** | Payments on an existing website | [`woocommerce`](../integrations/woocommerce) |

## Billing

| | What it does | Code |
| --- | --- | --- |
| **Invoices and quotes** | Sent by email, paid online, with automatic reminders | [`invoices`](../ruby/core/packs/invoices) |
| **Subscriptions and passes** | Weekly to yearly. Customers can pause or change them, and use them at the till | [`subscriptions`](../ruby/core/packs/subscriptions) |
| **Tax** | Rates per item, included in or added to prices | [`tax`](../ruby/core/packs/tax) |
| **Plans for shops** | Pricing plans for jwallet itself, and what each includes | [`billing`](../ruby/core/packs/billing) |

## Shop finances

| | What it does | Code |
| --- | --- | --- |
| **Payouts** | Daily, or instant for a fee, with an itemised list of sales | [`funds`](../ruby/core/packs/funds) |
| **Reports** | By day, hour, item, till, location and payment method, compared with the previous period. Calculated in real time in ClickHouse | [`reports`](../ruby/core/packs/reports) |
| **Bookkeeping** | Exports for Xero and QuickBooks, statements and email reports | [`reports`](../ruby/core/packs/reports) |
| **Disputes** | Evidence, deadlines and reserved funds | [`cases`](../ruby/core/packs/cases) |
| **Fraud checks** | Each payment gets a risk score. Scores from 60 need manual review, and scores from 90 are rejected | [`risk`](../ruby/core/packs/risk) |
| **Teams** | Multiple users and shops per organisation, with [role-based permissions](permissions.md) | [`accounts`](../ruby/core/packs/accounts) |

## Customer app

| | What it does | Code |
| --- | --- | --- |
| **Phone app** | Installable from the browser, with a code scanner and notifications | [`web`](../web) |
| **Savings pots** | With goals and round-ups | [`savings`](../ruby/core/packs/savings) |
| **Spending and budgets** | By month and category, with statements | [`spending`](../ruby/core/packs/spending) |
| **Passkeys and identity** | Sign in with a fingerprint or face, and get higher limits after identity verification | [`identity`](../ruby/core/packs/identity) |
| **Payment verification** | Customers can verify on their own device that a payment is in the signed log and that the log is unchanged | [`ledger_log`](../ruby/core/packs/ledger_log) |
| **Personal data** | Data export and account deletion | [`personal_data`](../ruby/core/packs/personal_data) |

## Developer tools

| | What it does | Code |
| --- | --- | --- |
| **REST API** | OpenAPI specification and documentation site | [`edge_api`](../ruby/edge_api) |
| **Webhooks** | Signed, retried for three days, and resendable. Senders scale automatically on Kubernetes ([details](architecture/0036-workers-follow-their-queues.md)) | [`webhook_dispatcher`](../ruby/webhook_dispatcher) |
| **Client libraries** | Ruby, Python and TypeScript, with a sample shop | [`sdks`](../sdks) |

## Operations

Not all of these are on the live demo yet. See [feature availability](architecture/hosting.md#feature-availability).

| | What it does | Code |
| --- | --- | --- |
| **Operations console** | Ledger, payments, disputes and reconciliation, for staff only | [`operators`](../ruby/core/packs/operators) |
| **Permissions** | 13 central policies cover 195 actions, with a generated [overview by role](permissions.md) | [`jwallet-policy`](../ruby/gems/jwallet-policy) |
| **Support search** | Customer lookup and support actions, all logged | [`support`](../ruby/core/packs/support) |
| **Fraud pattern detection** | Detects patterns across all payments within about a second, such as stolen cards used at many shops, chains of transfers, or accounts emptied in sequence | [`fraud_watch`](../python/fraud_watch) |
| **Fraud review** | Queue of flagged payments, with the reasons | [`risk_desk`](../ruby/core/packs/risk_desk) |
| **Status page and help desk** | Service status and help articles | [`status_page`](../ruby/core/packs/status_page) |
| **Feature flags** | Gradual rollout by shop, and shut-off within half a second. Failing features are disabled automatically | [`features`](../ruby/core/packs/features) |
| **Audit log** | Record of all staff access and changes | [`audit`](../ruby/core/packs/audit) |
| **Data lake** | Full history for Spark queries, such as the ledger on any past date, customer retention, or past events | [`lake`](../python/lake) |
| **Shadow testing** | New versions process real requests on a private copy, and every response is compared before release | [`deploy/shadow`](../deploy/shadow) |
| **Canary releases** | On Kubernetes, new versions start with 5% of the traffic and roll back automatically if they perform worse | [`canary`](../deploy/k8s/components/canary) |
| **Autoscaling** | On Kubernetes, workers scale with queue length | [`autoscale`](../deploy/k8s/components/autoscale) |
| **Live shop migration** | Moves a shop to another database cluster and back while it takes payments | [`placement`](../ruby/core/packs/placement) |
| **Cells** | Independent deployments, each with its own shops and database. Failures stay isolated, and shops move out of overloaded cells automatically | [`placement`](../ruby/core/packs/placement), [`test/cells`](../test/cells) |
| **Service mesh** | On Kubernetes, mutual TLS between services, with an allow list | [`mesh`](../deploy/k8s/components/mesh) |
| **Multi-region failover** | Database and `core` in three regions, with automatic failover. Tested with simulated regions, and not enabled on the demo | [`test/regions`](../test/regions) |
| **Expiring credentials** | On Kubernetes, every replica gets its own database password, valid for an hour. One command revokes them all | [`vault`](../deploy/k8s/components/vault) |
| **Demo data** | Simulated shops and customers that trade continuously, with a guided tour that follows one sale from all three sides | [`ruby/demo`](../ruby/demo) |
| **Engineering page** | `/engineering`: a live system map that follows one real payment, and short articles with measured results | [`web`](../web) |
| **Fraud demo** | `/demo/thief`: $240 is passed through new accounts. Three transfers succeed, Flink links them, and the fourth is blocked | [`ruby/demo`](../ruby/demo) |
| **Ledger race** | `/demo/race`: CockroachDB and [our own ledger engine](architecture/0029-a-ledger-engine-of-our-own.md) each recording 50,000 payments, replayed at real speed | [`web/components/race`](../web/components/race) |
| **Region failover demo** | `/demo/region`: recorded loss of any one of three simulated regions while customers paid | [`web/components/region`](../web/components/region) |
| **Engine page** | `/demo/engine`: up to 500 concurrent payments with injected failures, and a live balance check | [`web`](../web) |
| **Migration demo** | `/demo/move`: a recorded move of a shop between databases, second by second | [`test/move`](../test/move) |
| **Cells demo** | `/demo/cells`: two recorded runs, one with a failed cell and one with an overloaded cell | [`test/cells`](../test/cells) |
| **Public ledger log** | `/books`: the signed log of every entry, open for anyone to verify | [`ledger_log`](../ruby/core/packs/ledger_log) |
