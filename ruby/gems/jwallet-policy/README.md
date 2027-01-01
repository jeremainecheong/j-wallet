# jwallet-policy

Permissions for a shop's team and for jwallet's own staff. Core, edge_api, the mailer and the ops console all use it, and no other
code decides permissions. [The permissions as a table](../../../docs/permissions.md) ·
[Design](../../../docs/architecture/0033-who-may-do-what-is-in-one-place.md)

```ruby
Jwallet::Policy.member("CASHIER").may?("till/refunds#create")                 # => false
Jwallet::Policy.member("OWNER", shop_active: false).may?("payments.manage")   # => false, jwallet has stopped the shop
Jwallet::Policy.staff("ADMIN").may?("audit.read")                             # => true
```

| File | Contents |
| --- | --- |
| [`rules/team.cedar`](rules/team.cedar) | Permissions of each role on a shop's team |
| [`rules/staff.cedar`](rules/staff.cedar) | Permissions of jwallet's own staff |
| [`rules/actions.cedarschema`](rules/actions.cedarschema) | The permission each page and button requires |

## Command line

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

## Changing permissions

- **A new endpoint for a shop's team:** add a line to `actions.cedarschema`. Until then it returns an error, and
  `edge_api/spec/requests/permissions_spec.rb` fails.
- **A different rule:** change it in `team.cedar` or `staff.cedar`. Every rule needs an `@id`, which is shown when access is
  refused.
- **Then run `make permissions`** and review the changes in `docs/permissions.md`. The specs fail until you do.
- **A new role** also goes into `TEAM_ROLES` in `lib/jwallet/policy.rb`, core's table of memberships and the web app's `lib/team`.

One spec removes each rule in turn and expects at least one result to change, so unused and untested rules cannot remain.
