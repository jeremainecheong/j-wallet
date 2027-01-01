# 0033. Who may do what is written in one place, in Cedar

Status: accepted (2027-01-01)

## Context

"May this person do this?" was answered all over the code. Some 35 controllers each named a permission, core had a table of roles, and
support, features, the risk desk and the mailer each had a list of their own. Nobody could say what a cashier may do without
reading all of it, and nothing noticed an endpoint that forgot to ask.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/policy-dark.svg"><img src="../images/policy-light.svg" width="100%" alt="Two questions before anything happens. May this person do this? Thirteen rules in Cedar decide 195 actions, inside the service that asks, in under a microsecond; what no rule allows is refused. Is this feature on for this shop? Every copy of core keeps the switches in memory and reads changes twice a second, so a stop arrives within half a second; a feature that keeps failing switches itself off. A switch stops what begins, never what was promised."></picture>

The upper half is this decision; the lower half is [feature switches](0027-features-have-switches.md).

The rules are three files in [`jwallet-policy`](../../ruby/gems/jwallet-policy/README.md), written in [Cedar](https://www.cedarpolicy.com), a
language for such rules that comes from AWS and is open source. Core, edge_api, the mailer and the ops console all ask them. This is one of the 13 rules:

```cedar
@id("a-stopped-shop-closes-its-till")
forbid (
    principal in Role::"AT_THE_TILL",
    action,
    resource is Merchant
)
when { !resource.active };
```

**A list says which permission each page and button needs,** by the name Rails already has for it, such as `till/refunds#create`. A controller declares
nothing. A test goes through every endpoint a shop's team can reach and fails when one has no rule, or does not ask it.

**The answer is worked out in the process that asks.** There is no service to run, wait for or lose. A refund by a cashier is refused with no
network call.

**Core still decides.** It reads the role in the transaction that makes the change, so somebody removed a moment ago is refused. edge_api asks the same rules
with the role core gave it.

**[Who may do what](../permissions.md) is written from the rules,** and a test fails when it is out of date. So a change to a rule shows up in review as cells of a table
that change.

## When in doubt, no

| If | Then |
| --- | --- |
| No rule mentions it | No |
| One rule says yes and another no | No |
| The role is unknown | No |
| The action is unknown, for example misspelled | An error, for everybody. Never a quiet yes |
| A rule names something that does not exist | The service does not start |
| A rule fails while it is asked | An error. Cedar itself would skip the rule, and a skipped "forbid" lets people through |

## Speed

Cedar takes 160 to 200 microseconds for an answer here. Most depend only on the role and on whether the shop is active, so each is worked out once and then
remembered: less than a microsecond. Rules cannot change while a service runs, so nothing has to be forgotten. The one that depends on more, at which location an order is
handed over, is worked out every time. Loading takes about 60 milliseconds, once at the start. Measured on one cloud machine with 4 processors.

## How we know nothing changed

Before the move, every role was tried on every endpoint, at an open and at a stopped shop, at its own and at another location: 4,704 combinations. The answer
and the calls to core were written down and compared with the same after it. 4,692 are the same. The other 12 are a made-up role that no account can have: it could
read six pages and now can read none.

## Why not something else

- **[OPA](https://www.openpolicyagent.org)** is the better known one. It is a server to run beside each service and to ask over the network, or rules compiled to WebAssembly,
  and its language, Rego, is a general one. Cedar can only say who may do what, reads like a sentence, and checks rules against a
  schema before they run.
- **A Ruby table** would be enough for most of this today, and is what core had. It has no good answer for the rest: a stopped shop, a location, whatever comes next. Those end up
  as conditions in the code again, which is where this started.

## What it costs

- **A dependency by one person.** The Ruby binding, [`cedar_policy`](https://rubygems.org/gems/cedar_policy), has one maintainer and is not at 1.0. Cedar itself is not at risk, and only
  two files, `rules.rb` and `person.rb`, know the binding. It comes compiled for our servers, so nobody needs Rust.
- **A new endpoint needs a line in the list.** That is the point.
- **Changing a rule is a release.** For something a shop could set itself, such as an amount up to which a cashier may refund, the rule would stay here and
  the shop's amount would be passed in with the question. There is no such limit yet.

## Not in here

- Which of our services may call what in core: [`caller_permissions.rb`](../../ruby/core/lib/jwallet/core/caller_permissions.rb), one table already, about machines.
- API keys. A key can do all that the public API can.
- What must hold whoever asks, such as "a business always keeps one owner". That is not a permission, and is checked with the data.
