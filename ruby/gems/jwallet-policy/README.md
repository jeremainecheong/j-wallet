# jwallet-policy

Who may do what: a shop's team, and jwallet's own staff. Core, edge_api, the mailer and the ops console ask it, and nothing else decides.
[The answers as a table](../../../docs/permissions.md) · [Why it is built this way](../../../docs/architecture/0033-who-may-do-what-is-in-one-place.md)

```ruby
Jwallet::Policy.member("CASHIER").may?("till/refunds#create")                 # => false
Jwallet::Policy.member("OWNER", shop_active: false).may?("payments.manage")   # => false, jwallet has stopped the shop
Jwallet::Policy.staff("ADMIN").may?("audit.read")                             # => true
```

| File | Says |
| --- | --- |
| [`rules/team.cedar`](rules/team.cedar) | What each role on a shop's team may do |
| [`rules/staff.cedar`](rules/staff.cedar) | What jwallet's own staff may do |
| [`rules/actions.cedarschema`](rules/actions.cedarschema) | Which permission each page and button needs |

## Ask it from the command line

```console
$ bin/policy why CASHIER till/refunds#create
no
no rule permits it
$ bin/policy why OWNER payments.manage --stopped
no
a-stopped-shop-changes-nothing
$ bin/policy who app/payouts#create
yes  owner
yes  admin
no   developer
...
```

## Change something

- **A new endpoint for a shop's team:** give it a line in `actions.cedarschema`. Until then it answers with an error, and
  `edge_api/spec/requests/permissions_spec.rb` fails.
- **A different rule:** change it in `team.cedar` or `staff.cedar`. Every rule needs an `@id`, which is what a refusal quotes.
- **Then run `make permissions`** and read what changed in `docs/permissions.md`. The specs fail until you have.
- **A new role** also goes into `TEAM_ROLES` in `lib/jwallet/policy.rb`, core's table of memberships and the web app's `lib/team`.

One spec takes away each rule in turn and expects some answer to change, so a rule nobody needs or nobody tests cannot stay.
