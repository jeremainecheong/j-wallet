"""Every pod has a database user of its own, for an hour."""

from tech import Diagram

ALT = (
    "How a service gets into the database on Kubernetes. 1: Kubernetes gives each pod a token that says which service it is. 2: the pod shows it to "
    "Vault. 3: Vault asks Kubernetes whether the token is real. 4: Vault makes a user in CockroachDB for this pod alone, with the rights of the "
    "service's role, and gives the pod its password. 5: the pod connects with it. After half an hour the pod does the same again while people pay, and "
    "after an hour CockroachDB drops the first user. An old or guessed password is refused."
)


def draw(theme):
    d = Diagram(1290, 660, theme, ALT)
    d.group(26, 34, 1238, 440, "Kubernetes, with every connection encrypted by the mesh", "good", "kubernetes")
    kube = d.node(190, 170, "kubernetes", "Kubernetes", ["knows which pod", "is which service"])
    vault = d.node(645, 170, "vault", "Vault", rim="app")
    core = d.node(190, 390, "ruby", "a pod of core", rim="app")
    db = d.node(1080, 390, "cockroach", "CockroachDB", rim="data")
    d.wire((190, 270), core.T, ink="line", dash="4 4", label="1  a token for this pod", at=(190, 300))
    d.wire((core.R[0], 376), (560, 376), (560, 190), (vault.L[0], 190), ink="app", label=["2  I am core,", "here is my token"], at=(400, 376))
    d.wire((vault.L[0], 150), (kube.R[0], 150), ink="line", dash="4 4", label="3  is this token real?", at=(410, 150))
    d.wire(vault.R, (1080, 170), db.T, ink="data", label="4  a new user, for an hour", at=(880, 170))
    d.wire((core.R[0], 408), (db.L[0], 408), ink="good", label="5  payments, as core-1798749277-abc123", at=(730, 408), width=2.4)

    cards = [
        ("Key", "Nobody knows it", "The password is made for one pod, kept in its memory, and written down nowhere."),
        ("Repeat", "Replaced while paying", "2,245 requests while going back to the release without Vault and forward again: every one worked the first time."),
        ("ShieldCheck", "Vault may be away", "Killed with every login ended, as people paid: 948 requests, no payment missing."),
        ("Lock", "One command ends it", "vault.sh cut core ends every user and connection of core. Its pods get new ones."),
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
    return d
