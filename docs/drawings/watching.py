"""Metrics, logs, traces and alerts."""

from kit import Drawing

ALT = (
    "Every service exposes metrics to Prometheus and sends logs and traces through Alloy, which hides personal data, to Loki and Tempo. The money monitor "
    "reads the books itself and reports to Prometheus. Alertmanager sends alerts, each with a runbook. Grafana shows all of it."
)


def draw(theme):
    d = Drawing(1200, 520, theme, ALT)

    def card(x, y, w, h, icon, name, rows, main=False):
        ink, soft = ("on_solid", "on_solid_soft") if main else ("ink", "soft")
        d.box(x, y, w, h, fill="solid" if main else "card", rim="solid_rim" if main else "rim")
        d.icon(icon, x + 20, y + 20, 26, ink)
        d.text(x + 58, y + 40, name, 19, 600, ink)
        d.lines(x + 20, y + 72, rows, 15.5, ink=soft)

    card(40, 40, 260, 260, "Layers", "Every service", ["Ruby, Python and web"])
    card(40, 370, 260, 110, "Scale", "monitor", ["Reads the books itself,", "every few seconds"], main=True)
    for y, name in ((160, "Metrics"), (210, "Logs"), (260, "Traces")):
        d.box(60, y - 20, 220, 36, r=18, fill="wash", rim=None)
        d.text(80, y + 4, name, 16, 600)
    card(400, 40, 230, 110, "TrendingUp", "Prometheus", ["Numbers, targets", "and alert rules"])
    card(400, 190, 230, 110, "Filter", "Alloy", ["Masks personal data,", "then passes it on"])
    card(720, 190, 200, 110, "Search", "Loki, Tempo", ["Log lines, and one", "trace per payment"])
    card(720, 370, 440, 110, "Bell", "Alertmanager", ["Slack or Discord, and every alert links to the", "runbook that says what to do"])
    card(980, 40, 180, 260, "LayoutDashboard", "Grafana", ["Find a payment", "", "Money", "", "Services", "", "Infrastructure"])
    d.arrow((280, 158), (340, 158), (340, 95), (400, 95))
    d.arrow((280, 208), (400, 208))
    d.arrow((280, 258), (340, 258), (400, 258))
    d.arrow((630, 245), (720, 245))
    d.arrow((920, 245), (980, 245))
    d.arrow((630, 78), (980, 78))
    d.arrow((630, 118), (675, 118), (675, 425), (720, 425))
    d.arrow((300, 425), (366, 425), (366, 122), (400, 122))
    return d
