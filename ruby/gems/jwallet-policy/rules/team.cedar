// What people on a shop's team may do. Nobody may do anything that no rule here
// permits, and a forbid wins over every permit.
//
// Which page or button needs which permission is in actions.cedarschema.

// Reading: payments, balances, reports, the team list. Not for people hired for
// the till, so that somebody there for a Saturday does not see what the shop earns.
@id("the-office-sees-the-business")
permit (
    principal in Role::"THE_OFFICE",
    action in Action::"business.view",
    resource
);

@id("owners-and-admins-run-the-business")
permit (
    principal in Role::"RUNS_THE_BUSINESS",
    action in [
        Action::"till.sell",
        Action::"payments.manage",
        Action::"payouts.manage",
        Action::"developers.manage",
        Action::"customers.manage",
        Action::"account.manage",
        Action::"team.manage",
        Action::"billing.manage"
    ],
    resource
);

// An admin cannot make themselves an owner, or remove one.
@id("only-owners-change-owners")
permit (
    principal in Role::"OWNER",
    action in Action::"owners.manage",
    resource
);

// A developer can create API keys, and a key can do anything the API can. So
// developers may manage payments too: pretending otherwise would be a rule that
// one more click gets around. Paying the balance out is not in the API, and
// people's names and addresses are not a developer's business.
@id("developers-connect-and-take-payments")
permit (
    principal in Role::"DEVELOPER",
    action in [Action::"till.sell", Action::"payments.manage", Action::"developers.manage"],
    resource
);

@id("support-looks-after-customers")
permit (
    principal in Role::"SUPPORT",
    action in [Action::"till.sell", Action::"payments.manage", Action::"customers.manage"],
    resource
);

@id("cashiers-sell")
permit (
    principal in Role::"CASHIER",
    action in Action::"till.sell",
    resource
);

// Running the counter: its staff and their hours, its days, and refunds of what it sold.
@id("managers-sell-and-run-the-counter")
permit (
    principal in Role::"MANAGER",
    action in [Action::"till.sell", Action::"location.run"],
    resource
);

@id("everyone-knows-the-shop-they-work-for")
permit (
    principal in Role::"TEAM",
    action in Action::"team.belong",
    resource
);

// A shop that jwallet has stopped can be looked at but not changed, whatever the role.
@id("a-stopped-shop-changes-nothing")
forbid (
    principal,
    action,
    resource is Merchant
)
when { !resource.active }
unless { action in Action::"business.view" };

// Its till is closed, and that is all these people have.
@id("a-stopped-shop-closes-its-till")
forbid (
    principal in Role::"AT_THE_TILL",
    action,
    resource is Merchant
)
when { !resource.active };

// The online store hands orders over at one location. Somebody kept to other
// locations has no business with them. An empty list is nowhere, not everywhere.
@id("kept-to-their-locations")
forbid (
    principal,
    action == Action::"store.hand_over",
    resource
)
when { context has kept_to && !context.kept_to.contains(context.place) };
