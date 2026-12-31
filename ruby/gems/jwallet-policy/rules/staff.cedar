// What jwallet's own staff may do in the ops console. Everyone who can sign in
// may look; these are the things that take more than that.

@id("operators-act")
permit (
    principal in StaffRole::"ACTS",
    action in Action::"console.act",
    resource
);

// Who did what, who a deleted account was, and rules that refuse payments.
@id("administrators-decide-the-rest")
permit (
    principal in StaffRole::"ADMIN",
    action in Action::"console.administer",
    resource
);
