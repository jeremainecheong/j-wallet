# 0033. Centralised permissions with Cedar

Status: accepted (2027-01-01)

## Context

Authorization checks were spread over the code. Some 35 controllers each named a permission, core had a table of roles, and
support, features, the risk desk and the mailer each had their own list. Listing the permissions of a cashier required reading all
of it, and nothing detected an endpoint without a check.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/policy-dark.svg"><img src="../images/policy-light.svg" width="100%" alt="Authorization and feature flags. Thirteen Cedar policies decide 195 actions, inside the calling service, in under a microsecond; anything not allowed by a policy is denied. Every replica of core keeps the feature flags in memory and reads changes twice a second, so a change applies within half a second; a feature that keeps failing is turned off automatically. A flag stops new operations and lets existing ones finish."></picture>

The upper half shows this decision; the lower half shows [feature flags](0027-features-have-switches.md).

The rules are three files in [`jwallet-policy`](../../ruby/gems/jwallet-policy/README.md), written in
[Cedar](https://www.cedarpolicy.com), an open source policy language from AWS. Core, edge_api, the mailer and the ops console all
use them. This is one of the 13 rules:

```cedar
@id("a-stopped-shop-closes-its-till")
forbid (
    principal in Role::"AT_THE_TILL",
    action,
    resource is Merchant
)
when { !resource.active };
```

**One list maps every endpoint to a permission,** by its Rails name, such as `till/refunds#create`. Controllers declare nothing. A
test goes through every endpoint a shop's team can reach and fails if one has no rule or does not check it.

**Policies are evaluated in the calling process.** There is no separate service that adds latency or can fail. A refund by a
cashier is refused without a network call.

**Core makes the final decision.** It reads the role in the transaction that makes the change, so a team member who was just
removed is refused. edge_api evaluates the same rules with the role it received from core.

**The [permissions table](../permissions.md) is generated from the rules,** and a test fails when it is out of date. So a change
to a rule is visible in review as changed table cells.

## Deny by default

| Case | Result |
| --- | --- |
| No rule matches | Denied |
| One rule permits and another forbids | Denied |
| The role is unknown | Denied |
| The action is unknown, for example misspelled | An error for everybody, never a silent permit |
| A rule names something that does not exist | The service does not start |
| A rule fails during evaluation | An error. Cedar itself would skip the rule, and a skipped "forbid" would grant access |

## Speed

An evaluation in Cedar takes 160 to 200 microseconds here. Most results depend only on the role and on whether the shop is active,
so they are cached after the first evaluation: less than a microsecond. Rules cannot change while a service runs, so the cache
needs no invalidation. The one rule that depends on more, the location where an order is handed over, is evaluated every time.
Loading takes about 60 milliseconds, once at startup. Measured on one cloud machine with 4 processors.

## Migration check

Before the move, every role was tested on every endpoint, at an active and at a stopped shop, at its own and at another location:
4,704 combinations. The response and the calls to core were recorded and compared with the results after the move. 4,692 are
identical. The other 12 use an invalid role that no account can have: it could read six pages before and can now read none.

## Not chosen

- **[OPA](https://www.openpolicyagent.org)** is better known. It runs as a server next to each service and is queried over the
  network, or as rules compiled to WebAssembly, and its language, Rego, is general-purpose. Cedar is limited to authorization,
  easy to read, and validates rules against a schema before they run.
- **A Ruby table** would be enough for most of this today, and is what core had. It does not cover conditions such as a stopped
  shop or a location. Those would end up in the code again, which was the original problem.

## Cost

- **A dependency with a single maintainer.** The Ruby binding, [`cedar_policy`](https://rubygems.org/gems/cedar_policy), has one
  maintainer and is not at 1.0. Cedar itself does not have this risk, and only two files, `rules.rb` and `person.rb`, use the
  binding. It is precompiled for our servers, so Rust is not required.
- **Every new endpoint needs an entry in the list.** This is intended.
- **Changing a rule requires a release.** For a setting that a shop controls, such as the maximum refund by a cashier, the rule
  would stay here and the shop's value would be passed in as context. There is no such limit yet.

## Out of scope

- Which of our services may call what in core: [`caller_permissions.rb`](../../ruby/core/lib/jwallet/core/caller_permissions.rb),
  already a single table, for services rather than people.
- API keys. A key has full access to the public API.
- Rules that apply to everybody, such as "a business always keeps one owner". They are not permissions and are checked together
  with the data.
