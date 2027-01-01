# <picture><source media="(prefers-color-scheme: dark)" srcset="images/icons/store-dark.svg"><img src="images/icons/store-light.svg" width="26" alt=""></picture> Everything jwallet does

<picture><source media="(prefers-color-scheme: dark)" srcset="images/features-dark.svg"><img src="images/features-light.svg" width="100%" alt="The features of jwallet in eight groups: paying, regulars, at the counter, selling online, billing, money, for customers, and for developers and for running it. docs/features.md lists them all with links."></picture>

The last column links to the code. In [`core`](../ruby/core/packs), each subject has its own folder, and other folders can only use what it makes
public.

## Paying

| | What it does | Code |
| --- | --- | --- |
| **Scan to pay** | The till or a poster shows a code. The customer scans it with a phone to pay, and gets the stamp right away | [`wallet`](../ruby/core/packs/wallet) |
| **Wallet, card, or both** | A payment can use the balance first and a card for the rest | [`funding`](../ruby/core/packs/funding) |
| **No account needed** | Anyone can pay by card through a payment link or an online store | [`orders`](../ruby/core/packs/orders) |
| **Send, request, split** | Send money to a person by email, ask for money, or split a bill with friends | [`requests`](../ruby/core/packs/requests) |
| **Top-ups** | Add money from a card or a bank, by hand or automatically when the balance runs low | [`funding`](../ruby/core/packs/funding) |
| **Planned payments** | A transfer on a date, or every week or month | [`schedules`](../ruby/core/packs/schedules) |
| **Refunds** | Refund all or part of a payment. Rewards, tax and prepaid money are returned in proportion | [`payments`](../ruby/core/packs/payments) |

## Bringing people back

| | What it does | Code |
| --- | --- | --- |
| **Stamp cards and cash back** | They work with every way of paying, and the reward is an amount in the ledger | [`rewards`](../ruby/core/packs/rewards) |
| **Prepaid deals** | "Pay $50, get $55", or ten for the price of nine | [`deals`](../ruby/core/packs/deals) |
| **Gift cards** | Sold online or at the till. Whoever has the code can use the card | [`gift_cards`](../ruby/core/packs/gift_cards) |
| **Discount codes** | With limits, dates and a minimum | [`orders`](../ruby/core/packs/orders) |
| **Customers and campaigns** | See who comes back and who stopped coming, keep notes, and send messages to customers who agreed to them | [`customers`](../ruby/core/packs/customers) |

## At the counter

| | What it does | Code |
| --- | --- | --- |
| **Till** | Items with choices, open amounts, tips and tax | [`till`](../ruby/core/packs/till) |
| **Staff** | PINs, roles, hours worked and shared tips | [`staff`](../ruby/core/packs/staff) |
| **Several locations** | Each location has its own tills, opening hours and figures | [`locations`](../ruby/core/packs/locations) |
| **Closing the day** | Totals for each till since it was last closed | [`till`](../ruby/core/packs/till) |

## Selling online

| | What it does | Code |
| --- | --- | --- |
| **Online store** | A page for every shop, with order ahead and pickup times | [`store`](../ruby/core/packs/store) |
| **Items and stock** | One list for the store and the till | [`catalog`](../ruby/core/packs/catalog) |
| **Payment links and posters** | A link or a QR code that takes payment | [`orders`](../ruby/core/packs/orders) |
| **Buttons and WooCommerce** | Take payments on a website the shop already has | [`woocommerce`](../integrations/woocommerce) |

## Billing

| | What it does | Code |
| --- | --- | --- |
| **Invoices and quotes** | Sent by email and paid online, with automatic reminders | [`invoices`](../ruby/core/packs/invoices) |
| **Subscriptions and passes** | Weekly to yearly, paused or changed by the customer, used at the counter | [`subscriptions`](../ruby/core/packs/subscriptions) |
| **Tax** | Rates by item, included in prices or added | [`tax`](../ruby/core/packs/tax) |
| **Plans for shops** | What a shop pays jwallet, and what each plan includes | [`billing`](../ruby/core/packs/billing) |

## The shop's money

| | What it does | Code |
| --- | --- | --- |
| **Payouts** | Every day, or right away for a fee. Each payout lists the sales behind it | [`funds`](../ruby/core/packs/funds) |
| **Reports** | By day, hour, item, till, location and way of paying, compared with the period before. Calculated in ClickHouse, and includes a sale made a second ago | [`reports`](../ruby/core/packs/reports) |
| **Bookkeeping** | Files for Xero and QuickBooks, statements, and a report by email | [`reports`](../ruby/core/packs/reports) |
| **Disputes** | Evidence, deadlines and the money set aside | [`cases`](../ruby/core/packs/cases) |
| **Fraud checks** | Each payment gets a score. From 60 it waits for a person, and from 90 it is refused | [`risk`](../ruby/core/packs/risk) |
| **Teams** | Several people and shops in one organisation, [each role with its own rights](permissions.md) | [`accounts`](../ruby/core/packs/accounts) |

## For customers

| | What it does | Code |
| --- | --- | --- |
| **Phone app** | Installed from the browser, with a scanner and notifications | [`web`](../web) |
| **Savings pots** | With goals and round-ups | [`savings`](../ruby/core/packs/savings) |
| **Spending and budgets** | By month and kind, with statements | [`spending`](../ruby/core/packs/spending) |
| **Passkeys and identity** | Sign in with a fingerprint where you would type a code, and get higher limits once verified | [`identity`](../ruby/core/packs/identity) |
| **Proof of a payment** | Your own device checks that the payment is in the signed log and that the log was never changed | [`ledger_log`](../ruby/core/packs/ledger_log) |
| **Your data** | Download everything, or delete the account | [`personal_data`](../ruby/core/packs/personal_data) |

## For developers

| | What it does | Code |
| --- | --- | --- |
| **REST API** | Described in OpenAPI, with a documentation site | [`edge_api`](../ruby/edge_api) |
| **Webhooks** | Signed, retried for three days, and sent again on request. On Kubernetes more senders start in a rush ([how](architecture/0036-workers-follow-their-queues.md)) | [`webhook_dispatcher`](../ruby/webhook_dispatcher) |
| **Client libraries** | Ruby, Python and TypeScript, with a sample shop | [`sdks`](../sdks) |

## Running the platform

Some of these are in the code but not on the live demo yet. [This table](architecture/hosting.md#which-part-runs-where) shows which.

| | What it does | Code |
| --- | --- | --- |
| **Operations console** | Ledger, payments, disputes and reconciliation, for staff only | [`operators`](../ruby/core/packs/operators) |
| **Who may do what** | 13 rules in one place decide 195 actions, and [a page](permissions.md) written from them says it for every role | [`jwallet-policy`](../ruby/gems/jwallet-policy) |
| **Support search** | Find a customer, help them, and leave a record | [`support`](../ruby/core/packs/support) |
| **Fraud patterns** | Notices patterns across all payments within about a second, such as stolen cards used at many shops, money passed from account to account, or accounts emptied one after another | [`fraud_watch`](../python/fraud_watch) |
| **Fraud desk** | Payments that wait for a decision, with the reasons | [`risk_desk`](../ruby/core/packs/risk_desk) |
| **Status page and help desk** | Shows which parts are working, and answers questions | [`status_page`](../ruby/core/packs/status_page) |
| **Feature switches** | Turn a feature on for one shop first, then for more, and off within half a second. A feature that keeps failing turns itself off | [`features`](../ruby/core/packs/features) |
| **Audit log** | Who saw and changed what | [`audit`](../ruby/core/packs/audit) |
| **Data lake** | All of history in files that Spark can query, such as the books at the end of any day, how many new customers came back, or past events | [`lake`](../python/lake) |
| **Shadow testing** | A new version answers real requests on a private copy, and every answer is compared before any customer uses it | [`deploy/shadow`](../deploy/shadow) |
| **Gradual releases** | On Kubernetes, a new version gets 5% of the requests first. If it does worse, it is withdrawn automatically | [`canary`](../deploy/k8s/components/canary) |
| **Workers that follow their queues** | On Kubernetes, more workers start in a rush, depending on how much is waiting | [`autoscale`](../deploy/k8s/components/autoscale) |
| **Moving a shop** | Move a shop to another database cluster and back while it takes payments | [`placement`](../ruby/core/packs/placement) |
| **Cells** | Several complete copies, each with its own shops and database. One can break without affecting the others, and shops move away from a busy one automatically | [`placement`](../ruby/core/packs/placement), [`test/cells`](../test/cells) |
| **Service mesh** | On Kubernetes, encrypts what services say to each other and refuses whoever is not on the list | [`mesh`](../deploy/k8s/components/mesh) |
| **Losing a region** | The database and core in three regions, and the next one takes over by itself. Tested with simulated regions, and not switched on for the demo | [`test/regions`](../test/regions) |
| **Logins that expire** | On Kubernetes, every copy of a service has its own database password for an hour, and one command ends them all | [`vault`](../deploy/k8s/components/vault) |
| **Demo world** | Invented shops and customers that keep buying and selling automatically, with a guided path and a tour that follows one sale as the customer, the shop and the back office | [`ruby/demo`](../ruby/demo) |
| **Engineering marvels** | `/engineering`: a map of the system that lights up as one real payment passes through, then short stories, each with a measured result, how to repeat it and something to try | [`web`](../web) |
| **Follow the stolen money** | `/demo/thief`: pass $240 through new accounts, see core let three transfers through, Flink connect them and the fourth stopped | [`ruby/demo`](../ruby/demo) |
| **Race two ledgers** | `/demo/race`: a recorded run of CockroachDB and [our own ledger engine](architecture/0029-a-ledger-engine-of-our-own.md) writing down 50,000 payments each, at its real speed | [`web/components/race`](../web/components/race) |
| **Lose a whole region** | `/demo/region`: pick one of three simulated regions, and play back the recorded run in which it disappeared while customers paid | [`web/components/region`](../web/components/region) |
| **Engine page** | `/demo/engine`: up to 500 payments at once, things to break on purpose, and a total that has to hold | [`web`](../web) |
| **Recorded move** | `/demo/move`: a real move of a shop between databases, second by second | [`test/move`](../test/move) |
| **Recorded cells** | `/demo/cells`: two real runs, one with a broken cell and one with a busy cell | [`test/cells`](../test/cells) |
| **Public record** | `/books`: the signed log of every entry, which anyone can check | [`ledger_log`](../ruby/core/packs/ledger_log) |
