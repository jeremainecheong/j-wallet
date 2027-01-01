# <picture><source media="(prefers-color-scheme: dark)" srcset="images/icons/store-dark.svg"><img src="images/icons/store-light.svg" width="26" alt=""></picture> Everything jwallet does

<picture><source media="(prefers-color-scheme: dark)" srcset="images/features-dark.svg"><img src="images/features-light.svg" width="100%" alt="The features of jwallet in eight groups: paying, regulars, at the counter, selling online, billing, money, for customers, and for developers and for running it. docs/features.md lists them all with links."></picture>

The last column is the code. In [`core`](../ruby/core/packs) each subject is a folder of its own that others can use only through what it makes
public.

## Paying

| | What it does | Code |
| --- | --- | --- |
| **Scan to pay** | The till or a poster shows a code; the phone pays and the stamp lands at once | [`wallet`](../ruby/core/packs/wallet) |
| **Wallet, card, or both** | A payment can use the balance first and a card for the rest | [`funding`](../ruby/core/packs/funding) |
| **No account needed** | Payment links and stores take a card from anybody | [`orders`](../ruby/core/packs/orders) |
| **Send, request, split** | Money to a person by email, and bills shared between friends | [`requests`](../ruby/core/packs/requests) |
| **Top-ups** | From a card or a bank, by hand or whenever the balance runs low | [`funding`](../ruby/core/packs/funding) |
| **Planned payments** | A transfer on a date, or every week or month | [`schedules`](../ruby/core/packs/schedules) |
| **Refunds** | All or part. Rewards, tax and prepaid money go back in proportion | [`payments`](../ruby/core/packs/payments) |

## Bringing people back

| | What it does | Code |
| --- | --- | --- |
| **Stamp cards and cash back** | On every way of paying. The reward is an amount in the ledger | [`rewards`](../ruby/core/packs/rewards) |
| **Prepaid deals** | "Pay $50, get $55", or ten for the price of nine | [`deals`](../ruby/core/packs/deals) |
| **Gift cards** | Sold online or at the till, belonging to whoever has the code | [`gift_cards`](../ruby/core/packs/gift_cards) |
| **Discount codes** | With limits, dates and a minimum | [`orders`](../ruby/core/packs/orders) |
| **Customers and campaigns** | Who comes back, who stopped, notes, and messages to those who agreed | [`customers`](../ruby/core/packs/customers) |

## At the counter

| | What it does | Code |
| --- | --- | --- |
| **Till** | Items with choices, open amounts, tips and tax | [`till`](../ruby/core/packs/till) |
| **Staff** | PINs, roles, hours worked and shared tips | [`staff`](../ruby/core/packs/staff) |
| **Several locations** | Each with its tills, hours and figures | [`locations`](../ruby/core/packs/locations) |
| **Closing the day** | Totals for each till since it was last closed | [`till`](../ruby/core/packs/till) |

## Selling online

| | What it does | Code |
| --- | --- | --- |
| **Online store** | A page for every shop, with order ahead and pickup times | [`store`](../ruby/core/packs/store) |
| **Items and stock** | One list for the store and the till | [`catalog`](../ruby/core/packs/catalog) |
| **Payment links and posters** | A link or a QR code that takes payment | [`orders`](../ruby/core/packs/orders) |
| **Buttons and WooCommerce** | For websites that already exist | [`woocommerce`](../integrations/woocommerce) |

## Billing

| | What it does | Code |
| --- | --- | --- |
| **Invoices and quotes** | Sent by email, paid online, reminded by themselves | [`invoices`](../ruby/core/packs/invoices) |
| **Subscriptions and passes** | Weekly to yearly, paused or changed by the customer, used at the counter | [`subscriptions`](../ruby/core/packs/subscriptions) |
| **Tax** | Rates by item, included in prices or added | [`tax`](../ruby/core/packs/tax) |
| **Plans for shops** | What a shop pays jwallet, and what each plan includes | [`billing`](../ruby/core/packs/billing) |

## The shop's money

| | What it does | Code |
| --- | --- | --- |
| **Payouts** | Every day, or at once for a fee, each opening into the sales behind it | [`funds`](../ruby/core/packs/funds) |
| **Reports** | By day, hour, item, till, location and way of paying, next to the period before. Added up in ClickHouse, with the sale of a second ago in them | [`reports`](../ruby/core/packs/reports) |
| **Bookkeeping** | Files for Xero and QuickBooks, statements, and a report by email | [`reports`](../ruby/core/packs/reports) |
| **Disputes** | Evidence, deadlines and the money set aside | [`cases`](../ruby/core/packs/cases) |
| **Fraud checks** | A score from 60 waits for a person, from 90 is refused | [`risk`](../ruby/core/packs/risk) |
| **Teams** | Several people and shops in one organisation, [each role with its own rights](permissions.md) | [`accounts`](../ruby/core/packs/accounts) |

## For customers

| | What it does | Code |
| --- | --- | --- |
| **Phone app** | Installed from the browser, with a scanner and notifications | [`web`](../web) |
| **Savings pots** | With goals and round-ups | [`savings`](../ruby/core/packs/savings) |
| **Spending and budgets** | By month and kind, with statements | [`spending`](../ruby/core/packs/spending) |
| **Passkeys and identity** | A fingerprint in place of a code; higher limits once verified | [`identity`](../ruby/core/packs/identity) |
| **Proof of a payment** | Checked on your own device: it is in the sealed record, and the record never changed | [`ledger_log`](../ruby/core/packs/ledger_log) |
| **Your data** | Download everything, or delete the account | [`personal_data`](../ruby/core/packs/personal_data) |

## For developers

| | What it does | Code |
| --- | --- | --- |
| **REST API** | Described in OpenAPI, with a documentation site | [`edge_api`](../ruby/edge_api) |
| **Webhooks** | Signed, retried for three days, and sent again on request. On Kubernetes more senders start in a rush ([how](architecture/0036-workers-follow-their-queues.md)) | [`webhook_dispatcher`](../ruby/webhook_dispatcher) |
| **Client libraries** | Ruby, Python and TypeScript, with a sample shop | [`sdks`](../sdks) |

## Running the platform

Some of these are in the code and not on the live demo yet. [Which part runs where](architecture/hosting.md#which-part-runs-where) says which.

| | What it does | Code |
| --- | --- | --- |
| **Operations console** | Ledger, payments, disputes and reconciliation, for staff only | [`operators`](../ruby/core/packs/operators) |
| **Who may do what** | 13 rules in one place decide 195 actions, and [a page](permissions.md) written from them says it for every role | [`jwallet-policy`](../ruby/gems/jwallet-policy) |
| **Support search** | Find a customer, help them, and leave a record | [`support`](../ruby/core/packs/support) |
| **Fraud patterns** | Stolen cards spread over many shops, money passed along, accounts emptied one after the other: seen across all payments within about a second | [`fraud_watch`](../python/fraud_watch) |
| **Fraud desk** | Payments that wait for a decision, with the reasons | [`risk_desk`](../ruby/core/packs/risk_desk) |
| **Status page and help desk** | What is up, and answers to questions | [`status_page`](../ruby/core/packs/status_page) |
| **Feature switches** | A feature for one shop first, then for more, and off within half a second. One that keeps failing turns itself off | [`features`](../ruby/core/packs/features) |
| **Audit log** | Who saw and changed what | [`audit`](../ruby/core/packs/audit) |
| **Data lake** | All of history in files that Spark can ask: the books at the end of any day, how many new customers came back, past events once more | [`lake`](../python/lake) |
| **Shadow testing** | A new version answers real requests on a private copy, and every answer is compared before anybody meets it | [`deploy/shadow`](../deploy/shadow) |
| **Gradual releases** | On Kubernetes, 5% of the requests first. A version that is worse goes away by itself | [`canary`](../deploy/k8s/components/canary) |
| **Workers that follow their queues** | On Kubernetes, more workers in a rush, by how much waits | [`autoscale`](../deploy/k8s/components/autoscale) |
| **Moving a shop** | To another database cluster and back, while it takes payments | [`placement`](../ruby/core/packs/placement) |
| **Cells** | Several complete copies, each with its own shops and database. One can break without the others noticing, and shops leave a busy one by themselves | [`placement`](../ruby/core/packs/placement), [`test/cells`](../test/cells) |
| **Service mesh** | On Kubernetes, encrypts what services say to each other and refuses whoever is not on the list | [`mesh`](../deploy/k8s/components/mesh) |
| **Losing a region** | The database and core in three regions, and the next one takes over by itself. Practised with simulated regions, not switched on for the demo | [`test/regions`](../test/regions) |
| **Logins that expire** | On Kubernetes, every copy of a service has its own database password for an hour, and one command ends them all | [`vault`](../deploy/k8s/components/vault) |
| **Demo world** | Invented shops and people that keep going by themselves, a guided way through it, and a tour that follows one sale through all three sides | [`ruby/demo`](../ruby/demo) |
| **Engineering marvels** | `/engineering`: a living map that one real payment lights up part by part, then short stories, each with the measured result, how to repeat it and something to try | [`web`](../web) |
| **Follow the stolen money** | `/demo/thief`: pass $240 through new accounts, see core let three transfers through, Flink connect them and the fourth stopped | [`ruby/demo`](../ruby/demo) |
| **Race two ledgers** | `/demo/race`: a recorded run of CockroachDB and [our own ledger engine](architecture/0029-a-ledger-engine-of-our-own.md) writing down 50,000 payments each, at its real speed | [`web/components/race`](../web/components/race) |
| **Lose a whole region** | `/demo/region`: pick one of three simulated regions, and play back the recorded run in which it disappeared while customers paid | [`web/components/region`](../web/components/region) |
| **Engine page** | `/demo/engine`: up to 500 payments at once, things to break on purpose, and a total that has to hold | [`web`](../web) |
| **Recorded move** | `/demo/move`: a real move of a shop between databases, second by second | [`test/move`](../test/move) |
| **Recorded cells** | `/demo/cells`: two real runs, one with a broken cell and one with a busy cell | [`test/cells`](../test/cells) |
| **Public record** | `/books`: the signed log of every entry, for anybody to check | [`ledger_log`](../ruby/core/packs/ledger_log) |
