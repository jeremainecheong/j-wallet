"""The demo's one server on AWS, closed and public."""

from kit import Drawing

ALT = (
    "One EC2 instance runs k3s with everything on it. Closed, it has no open ports and is reached from a laptop by SSH over Session Manager. "
    "Public, visitors reach Traefik over HTTPS on ports 80 and 443, and backups go to a private S3 bucket."
)


def draw(theme):
    d = Drawing(1200, 440, theme, ALT)

    def outside(y, icon, name, rows):
        d.box(40, y, 270, 112)
        d.icon(icon, 60, y + 20, 26)
        d.text(98, y + 40, name, 19, 600)
        d.lines(60, y + 70, rows, 15.5, ink="soft")

    outside(70, "Monitor", "Your laptop", ["jw-aws up, deploy, stop.", "Closed and public"])
    outside(258, "Users", "Visitors", ["Over HTTPS.", "Public only"])
    d.box(470, 40, 690, 360, r=20)
    d.text(498, 80, "One EC2 instance, k3s", 20, 600)
    d.text(1132, 79, "the whole stack", 15.5, 400, "faint", "end")
    d.box(498, 104, 150, 268, r=14, fill="solid", rim=None)
    d.icon("Lock", 556, 180, 34, "on_solid")
    d.text(573, 246, "Traefik", 18, 600, "on_solid", "middle")
    d.text(573, 270, "the website's way in", 15, 400, "on_solid_soft", "middle")
    for y, title, names in (
        (104, "Services", ["web", "edge_api", "core", "orchestrator", "recon", "stripe_bridge", "webhook_dispatcher", "mailer"]),
        (252, "Data", ["CockroachDB", "Kafka", "Redis", "Temporal"]),
    ):
        h = 132 if title == "Services" else 120
        d.box(668, y, 464, h, r=14, fill="wash", rim=None)
        d.label(688, y + 29, title)
        cx, cy = 688, y + 44
        for name in names:
            w = d.measure(name, 15, 500) + 24
            if cx + w > 1116:
                cx, cy = 688, cy + 40
            d.box(cx, cy, w, 32, r=16, fill="card", rim="rim", width=1)
            d.text(cx + 12, cy + 21, name, 15, 500)
            cx += w + 8
    d.arrow((310, 126), (470, 126))
    d.note(392, 126, "SSH over SSM")
    d.arrow((310, 314), (498, 314))
    d.note(392, 314, "80, 443")
    d.text(688, 354, "On its own disk, with nothing managed to pay for", 15, 400, "soft")
    return d
