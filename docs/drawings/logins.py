"""Every pod has a database user of its own, for an hour."""

from tech import Diagram

ALT = (
    "Short-lived database credentials on Kubernetes. 1: Kubernetes gives each pod a token that proves its service. 2: the pod logs in to Vault with it. 3: Vault verifies the token with "
    "Kubernetes. 4: Vault creates a CockroachDB user for this pod alone, with the rights of the service's role, and returns the password. 5: the pod connects with it. After half an hour the "
    "pod gets a new user without interrupting payments, and after an hour CockroachDB drops the first one. Expired or guessed passwords are refused."
)


def draw(theme):
    d = Diagram(1290, 660, theme, ALT)
    d.group(26, 34, 1238, 440, "Kubernetes, with every connection encrypted (mTLS)", "good", "kubernetes")
    kube = d.node(190, 170, "kubernetes", "Kubernetes", ["verifies pod", "identity"])
    vault = d.node(645, 170, "vault", "Vault", rim="app")
    core = d.node(190, 390, "ruby", "core pod", rim="app")
    db = d.node(1080, 390, "cockroach", "CockroachDB", rim="data")
    d.wire((190, 270), core.T, ink="line", dash="4 4", label="1  pod token", at=(190, 300))
    d.wire((core.R[0], 376), (560, 376), (560, 190), (vault.L[0], 190), ink="app", label=["2  log in with", "the pod token"], at=(400, 376))
    d.wire((vault.L[0], 150), (kube.R[0], 150), ink="line", dash="4 4", label="3  verify token", at=(410, 150))
    d.wire(vault.R, (1080, 170), db.T, ink="data", label="4  create 1-hour user", at=(880, 170))
    d.wire((core.R[0], 408), (db.L[0], 408), ink="good", label="5  payments, as core-1798749277-abc123", at=(730, 408), width=2.4)

    cards = [
        ("Key", "No shared password", "Each password is generated for one pod, held in memory and never stored."),
        ("Repeat", "Rotation under load", "2,245 requests during a rollback to the release without Vault and forward again: none failed."),
        ("ShieldCheck", "Vault outage", "Vault killed and every login expired under load: 948 requests, no payment lost."),
        ("Lock", "Revocation", "vault.sh cut core ends every user and connection of core. Its pods get new ones."),
    ]
    for i, (glyph, name, words) in enumerate(cards):
        x = 26 + i * 312.6
        d.panel(x, 494, 300, 142)
        d.icon(glyph, x + 16, 510, 26)
        d.text(x + 54, 529, name, 17, 600)
        line, out = "", []
        for word in words.split():
            if d.measure(f"{line} {word}", 15.5, 400) > 266:
                out.append(line)
                line = word
            else:
                line = f"{line} {word}".strip()
        for j, words_row in enumerate([*out, line]):
            d.text(x + 16, 563 + j * 23, words_row, 15.5, 400, "soft")
    d.key(("line", "4 4", "identity check"), ("app", None, "login"), ("data", None, "user created"), ("good", None, "database connection"))
    return d
