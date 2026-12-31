"""Metrics, logs, traces and alerts."""

from tech import Diagram

ALT = (
    "Prometheus reads metrics from every service. Logs and OpenTelemetry traces go through Alloy, which hides personal data, to Loki and Tempo. The monitor, "
    "in Python, reads the books every few seconds and reports to Prometheus as well. Its 53 alert rules go to Alertmanager and on to Slack or "
    "Discord, and every alert links to a runbook. Grafana shows all of it: find a payment, money, services and infrastructure."
)


def draw(theme):
    d = Diagram(1290, 620, theme, ALT)
    d.group(30, 40, 260, 330, "Every service", "app", "docker")
    for x, y, logo, name in ((96, 126, "ruby", "Ruby"), (224, 126, "nextjs", "web"), (96, 236, "python", "Python"), (224, 236, "cockroach", "Cockroach")):
        d.node(x, y, logo, name, size=54, title_size=16)
    d.text(160, 326, "a trace id follows each payment,", 14.5, 400, "soft", "middle")
    d.text(160, 347, "through Kafka and Temporal too", 14.5, 400, "soft", "middle")
    monitor = d.node(160, 474, "python", "monitor", ["reads the books", "every few seconds"], rim="watch")
    prom = d.node(640, 110, "prometheus", "Prometheus", ["53 alert rules,", "kept 15 days"])
    alloy = d.node(460, 300, "grafana", "Alloy", ["hides personal", "data first"], badge="opentelemetry")
    loki = d.node(700, 250, "loki", "Loki", "logs, 7 days")
    tempo = d.node(700, 400, "tempo", "Tempo", "traces, 3 days")
    grafana = d.node(920, 250, "grafana", "Grafana", size=76)
    alert = d.node(920, 474, "prometheus", "Alertmanager", ["groups, mutes,", "says when it is over"])
    chat = d.node(1160, 474, "slack", "Slack or Discord", ["with a link to", "the runbook"], badge="discord")

    d.wire((296, 110), prom.L, ink="sync", label="metrics", number=1)
    d.wire((296, 300), alloy.L, ink="event", label="OTLP", number=2, at=(388, 300))
    d.wire(alloy.R, (580, 300), (580, 250), loki.L, ink="event")
    d.wire(alloy.R, (580, 300), (580, 400), tempo.L, ink="event")
    d.wire(monitor.R, (342, 474), (342, 130), (prom.L[0], 130), ink="watch", label="is the money right?", at=(342, 404), number=3)
    d.wire((prom.R[0], 96), (920, 96), grafana.T, ink="sync")
    d.wire(loki.R, grafana.L, ink="event")
    d.wire(tempo.R, (800, 400), (800, 270), (grafana.L[0], 270), ink="event")
    d.wire((prom.R[0], 128), (1000, 128), (1000, 420), (920, 420), alert.T, ink="bad", label="alerts", at=(860, 128))
    d.wire(alert.R, chat.L, ink="bad", number=4)
    d.group(1036, 40, 224, 330, "Dashboards", "watch", glyph="LayoutDashboard", dash="7 5")
    for i, (glyph, name, what) in enumerate(
        [
            ("Search", "Find a payment", "its trace and logs"),
            ("Scale", "Money", "is anything stuck?"),
            ("Activity", "Services", "speed, errors, load"),
            ("Layers", "Infrastructure", "database, queues, disk"),
        ]
    ):
        d.icon(glyph, 1056, 96 + i * 68, 26, "ink")
        d.text(1096, 108 + i * 68, name, 16, 600)
        d.text(1096, 128 + i * 68, what, 14.5, 400, "soft")
    d.wire(grafana.R, (1030, 250), ink="line")
    d.legend(400, 584, ("sync", None, "metrics"), ("event", None, "logs, traces"), ("watch", None, "the money"), ("bad", None, "alerts"))
    return d
