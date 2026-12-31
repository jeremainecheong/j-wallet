# Who may do what

Written by `make permissions` from the rules in `ruby/gems/jwallet-policy/rules`. Do not edit it: change the rules, run that,
and the difference here is what the change does. Why it works this way: [0033](architecture/0033-who-may-do-what-is-in-one-place.md).

## A shop's team

|  | Owner | Admin | Developer | Support | Viewer | Manager | Cashier |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `business.view` | yes | yes | yes | yes | yes |  |  |
| `till.sell` | yes | yes | yes | yes |  | yes | yes |
| `location.run` |  |  |  |  |  | yes |  |
| `payments.manage` | yes | yes | yes | yes |  |  |  |
| `payouts.manage` | yes | yes |  |  |  |  |  |
| `developers.manage` | yes | yes | yes |  |  |  |  |
| `customers.manage` | yes | yes |  | yes |  |  |  |
| `account.manage` | yes | yes |  |  |  |  |  |
| `team.manage` | yes | yes |  |  |  |  |  |
| `billing.manage` | yes | yes |  |  |  |  |  |
| `owners.manage` | yes |  |  |  |  |  |  |
| `team.belong` | yes | yes | yes | yes | yes | yes | yes |

At a shop that jwallet has stopped, only this is left:

|  | Owner | Admin | Developer | Support | Viewer | Manager | Cashier |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `business.view` | yes | yes | yes | yes | yes |  |  |

## jwallet's staff

Everybody who can sign in to the console may look.

|  | Viewer | Operator | Admin |
| --- | --- | --- | --- |
| `console.act` |  | yes | yes |
| `console.administer` |  |  | yes |

## What each permission is enough for

`till/refunds#create` is a page or button as Rails names it. One that stands in two places needs only one of them.

**business.view**: `app/billing#invoices`, `app/billing#show`, `app/customer_messages#index`, `app/customers#index`, `app/customers#show`, `app/deals#index`, `app/gift_cards#show`, `app/payouts#options`, `app/reports#books`, `app/reports#calendar`, `app/reports#emails`, `app/reports#entries`, `app/reports#journal`, `app/reports#sales`, `app/reports#save_emails`, `app/reports#statement`, `app/rewards#show`, `app/shifts#index`, `app/staff#index`, `app/staff_settings#report`, `app/staff_settings#show`, `app/subscriptions#show`, `hear.sales`, `invoicing/overviews#settings`, `invoicing/overviews#summary`, `reports.receive`, `store.hand_over`, `team.see`, `till.see_amounts`, `till/closings#index`, `till/closings#now`, `till/closings#show`, `till/orders#closed`, `till/orders#index`, `till/passes#index`, `till/registers#day`, `till/registers#show`, `till/sales#index`, `till/sales#show`, `till/stores#show`, `v1/accounts#show`, `v1/balance#show`, `v1/disputes#index`, `v1/disputes#show`, `v1/holds#index`, `v1/invoices#index`, `v1/invoices#show`, `v1/orders#card_payment`, `v1/orders#index`, `v1/orders#receipt`, `v1/orders#show`, `v1/payment_links#index`, `v1/payment_links#show`, `v1/payouts#index`, `v1/payouts#show`, `v1/payouts#transactions`, `v1/refunds#index`, `v1/refunds#show`, `v1/subscription_plans#index`, `v1/subscription_plans#show`, `v1/subscriptions#index`, `v1/subscriptions#payments`, `v1/subscriptions#show`, `v1/subscriptions#uses`, `v1/webhook_endpoints#deliveries`, `v1/webhook_endpoints#delivery`, `v1/webhook_endpoints#index`, `v1/webhook_endpoints#show`

**till.sell**: `till/closings#create`, `till/closings#now`, `till/orders#closed`, `till/orders#index`, `till/orders#stage`, `till/passes#index`, `till/passes#undo`, `till/people#clock`, `till/people#create`, `till/people#destroy`, `till/registers#show`, `till/sales#cancel`, `till/sales#create`, `till/sales#index`, `till/sales#show`, `till/stock#update`, `till/stores#pause`, `till/stores#prep`, `till/stores#show`

**location.run**: `app/shifts#create`, `app/shifts#destroy`, `app/shifts#index`, `app/shifts#update`, `app/staff#create`, `app/staff#destroy`, `app/staff#index`, `app/staff#update`, `app/staff_settings#report`, `app/staff_settings#show`, `till.see_amounts`, `till/closings#index`, `till/closings#show`, `till/orders#cancel`, `till/refunds#create`, `till/registers#day`

**payments.manage**: `hear.disputes`, `invoicing/overviews#update`, `till/items#archive`, `till/items#create`, `till/items#update`, `till/orders#cancel`, `till/photos#create`, `till/refunds#create`, `till/registers#update`, `till/stores#update`, `v1/disputes#close`, `v1/disputes#update`, `v1/invoices#cancel`, `v1/invoices#create`, `v1/invoices#deliver`, `v1/invoices#discard`, `v1/invoices#record_payment`, `v1/invoices#remind`, `v1/invoices#remove_payment`, `v1/invoices#update`, `v1/orders#capture`, `v1/orders#confirm`, `v1/orders#create`, `v1/orders#void`, `v1/payment_links#create`, `v1/payment_links#update`, `v1/refunds#create`, `v1/subscription_plans#create`, `v1/subscription_plans#update`, `v1/subscriptions#cancel`, `v1/subscriptions#pause`, `v1/subscriptions#resume`, `v1/subscriptions#use`

**payouts.manage**: `app/payouts#create`, `app/payouts#schedule`, `hear.payouts`

**developers.manage**: `api_keys.manage`, `v1/webhook_endpoints#create`, `v1/webhook_endpoints#disable`, `v1/webhook_endpoints#resend`, `v1/webhook_endpoints#resend_failed`, `v1/webhook_endpoints#test`

**customers.manage**: `app/customer_messages#thank`, `app/customer_notes#create`, `app/customer_notes#destroy`, `customers.see_contacts`

**account.manage**: `app/customer_messages#automatic`, `app/customer_messages#create`, `app/customer_messages#stop_automatic`, `app/customers#lapsed_days`, `app/deals#create`, `app/deals#stop`, `app/discounts#create`, `app/discounts#stop`, `app/gift_cards#update`, `app/locations#create`, `app/locations#destroy`, `app/locations#update`, `app/protection#update`, `app/reports#save_books`, `app/reports#time_zone`, `app/rewards#destroy`, `app/rewards#update`, `app/tax#archive_rate`, `app/tax#save_rate`, `app/tax#update`, `app/tills#create`, `app/tills#destroy`, `app/tills#update`, `hear.by_email`, `organisation.rename`, `v1/accounts#onboarding_link`

**team.manage**: `app/shifts#create`, `app/shifts#destroy`, `app/shifts#update`, `app/staff#create`, `app/staff#destroy`, `app/staff#update`, `app/staff_settings#update`, `team.change`, `team.invite`, `team.see_history`

**billing.manage**: `app/billing#plan`, `app/billing#portal`, `app/billing#sync`

**owners.manage**: `team.change_owner`

**team.belong**: `app/discounts#index`, `app/features#show`, `app/locations#index`, `app/protection#show`, `app/tax#show`, `app/tills#index`, `hear.orders`, `store.hand_over`

**console.act**: `customers.see_details`, `customers.stop`, `features.change`, `help.answer`, `risk.decide`, `status.write`

**console.administer**: `audit.read`, `deleted_accounts.look_up`, `risk.make_rules`
