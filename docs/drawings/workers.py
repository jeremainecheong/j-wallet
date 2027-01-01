"""Workers that follow their queues, on Kubernetes. Figures: docs/scorecard.md, "Workers that follow their queues"."""

from tech import Diagram

ALT = (
    "Queue-based autoscaling. Payments become events in Kafka. The webhook dispatcher records which shops to notify, the webhook delivery worker sends the webhooks, and the mail consumer "
    "turns events into emails. KEDA reads the consumer lag from Kafka and the number of due webhooks from the monitor, and scales each worker from one to four or six replicas. In a burst of "
    "15,000 webhooks all were delivered after 82 seconds instead of 119, and none was lost."
)


def draw(theme):
    d = Diagram(1290, 760, theme, ALT)
    core = d.node(84, 130, "ruby", "core", "500 sales a second", rim="app", sub_size=14.5)
    d.group(190, 34, 800, 430, "Kubernetes", "cluster", "kubernetes")
    kafka = d.node(280, 130, "kafka", "Kafka", ["payments and ledger,", "12 partitions each"])
    d.wire(core.R, kafka.L, ink="event")

    def crew(x, y, many, name):
        """One worker always runs. Outlined slots: replicas KEDA can add."""
        for i in range(many):
            a = x + i * 42
            d.box(a, y, 36, 36, r=6, fill="tile" if i == 0 else "none", rim="app" if i == 0 else "faint", width=1.4, dash=None if i == 0 else "4 3")
            d.logo("ruby", a + 8, y + 8, 20)
        d.text(x, y + 58, name, 16.5, 600)
        d.text(x, y + 78, f"1 to {many}", 15, 400, "soft")

    crew(460, 90, 4, "webhook-dispatcher")
    crew(460, 226, 4, "mail-consumer")
    crew(710, 90, 6, "webhook-delivery")
    d.wire((kafka.R[0], 116), (452, 116), ink="event")
    d.wire((kafka.R[0], 140), (400, 140), (400, 244), (452, 244), ink="event")
    d.wire((632, 108), (702, 108), ink="event")
    shops = d.node(1130, 110, None, "Shops' servers", "0.15 s response time", glyph="Webhook")
    d.wire((964, 108), (shops.L[0], 108), ink="outside")
    keda = d.node(480, 390, "keda", "KEDA", ["up fast,", "down slowly"], side=True)
    monitor = d.node(840, 390, "python", "monitor", ["webhooks", "due"], side=True)
    d.wire((280, kafka.B[1]), (280, 390), keda.L, ink="watch", dash="6 4", label="consumer lag", at=(340, 390))
    d.wire(monitor.L, (600, 390), ink="watch", dash="6 4", label="every 5 s", at=(700, 390))
    d.text(1030, 300, "One unresponsive shop", 16, 600)
    for i, row in enumerate(("counts for at most 500 items,", "so it adds one worker,", "not all of them")):
        d.text(1030, 322 + i * 21, row, 15, 400, "soft")
    d.text(1030, 412, "Queue metric unavailable", 16, 600)
    d.text(1030, 434, "no scaling change", 15, 400, "soft")

    d.text(40, 516, "Time to deliver 15,000 webhooks", 17, 600)
    for y, name, value, ink in ((536, "One worker each", 119, "faint"), (578, "Autoscaled", 82, "good")):
        d.text(196, y + 20, name, 16, 500, "ink", "end")
        w = value / 119 * 860
        d.box(212, y, w, 28, r=4, fill=ink, rim=None)
        d.text(212 + w + 12, y + 20, f"{value} s", 16, 600, tabular=True)
    d.panel(
        30,
        632,
        1230,
        100,
        "Lost: none",
        [
            "KEDA and a sender killed during the peak: all 15,000 arrived, 17 of them twice, because the sender died before recording them as sent.",
            "Measured on one 4-core machine, shared with the database and the simulated shops",
        ],
        15.5,
    )
    d.key(("event", None, "event"), ("watch", "6 4", "queue length"), ("outside", None, "webhook"))
    return d
