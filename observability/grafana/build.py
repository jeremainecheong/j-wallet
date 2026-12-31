#!/usr/bin/env python3
"""Writes grafana/dashboards/*.json. Run it after changing a dashboard here:

    python3 observability/grafana/build.py          # write
    python3 observability/grafana/build.py --check  # fail if the files are stale

The JSON is generated because Grafana's format repeats a hundred lines per
panel; this file holds only what each panel asks and how it is drawn.
"""

import json
import pathlib
import sys

OUT = pathlib.Path(__file__).parent / "dashboards"
PROMETHEUS, LOKI, TEMPO = ({"type": t, "uid": t} for t in ("prometheus", "loki", "tempo"))
PYROSCOPE = {"type": "grafana-pyroscope-datasource", "uid": "pyroscope"}
CPU = "process_cpu:cpu:nanoseconds:cpu:nanoseconds"

# Validated for colour blindness on Grafana's dark panel. Series take them in
# this order; status colours are only ever used for state.
SERIES = ["#338ced", "#e76624", "#00a888", "#d28e05", "#e24d8b", "#0aac23", "#9887ef", "#eb6263"]
GOOD, WARNING, CRITICAL, NEUTRAL = "#0aac23", "#fbb315", "#dc3c3d", "#d8d9da"


# Services whose profiles Pyroscope has, by the name they give themselves.
PROFILED = (
    *("core", "core-settlements", "core-ledger-log", "core-fraud-findings", "core-reports-feed", "edge-api", "orchestrator", "stripe-bridge"),
    *("stripe-bridge-worker", "stripe-bridge-sweeper", "webhook-dispatcher", "webhook-delivery", "mail-consumer", "mail-sender", "cockroach"),
)

EMPTY = [{"type": "special", "options": {"match": "null", "result": {"text": "No data yet", "color": NEUTRAL}}}]


class Board:
    """Lays panels out left to right on Grafana's 24 columns."""

    def __init__(self, uid, title, description, variables=(), refresh="30s", since="now-3h"):
        self.panels, self.x, self.y, self.row_height = [], 0, 0, 0
        self.meta = {
            "uid": uid,
            "title": title,
            "description": description,
            "refresh": refresh,
            "schemaVersion": 41,
            "time": {"from": since, "to": "now"},
            "timezone": "browser",
            "editable": False,
            "graphTooltip": 1,
            "tags": ["jwallet"],
            "templating": {"list": list(variables)},
            "links": [
                {
                    "type": "dashboards",
                    "tags": ["jwallet"],
                    "title": "Dashboards",
                    "asDropdown": False,
                    "includeVars": False,
                    "keepTime": True,
                }
            ],
        }

    def heading(self, title):
        self.y, self.x, self.row_height = self.y + self.row_height, 0, 0
        self._place({"type": "row", "title": title, "collapsed": False, "panels": []}, 24, 1)

    def add(self, panel, width, height):
        self._place(panel, width, height)

    def _place(self, panel, width, height):
        if self.x + width > 24:
            self.x, self.y, self.row_height = 0, self.y + self.row_height, 0
        panel["id"] = len(self.panels) + 1
        panel["gridPos"] = {"x": self.x, "y": self.y, "w": width, "h": height}
        self.x, self.row_height = self.x + width, max(self.row_height, height)
        self.panels.append(panel)

    def json(self):
        return json.dumps({**self.meta, "panels": self.panels}, indent=1) + "\n"


def targets(queries, instant=False, table=False):
    """queries: an expression, or {legend: expression}."""
    if isinstance(queries, str):
        queries = {"": queries}
    return [
        {
            "refId": chr(65 + i),
            "datasource": PROMETHEUS,
            "expr": expr,
            "legendFormat": legend or "__auto",
            "instant": instant,
            "range": not instant,
            **({"format": "table"} if table else {}),
        }
        for i, (legend, expr) in enumerate(queries.items())
    ]


def steps(*pairs):
    return {"mode": "absolute", "steps": [{"color": color, "value": value} for value, color in pairs]}


def stat(title, expr, description, unit="short", warn=None, bad=None, words=None, bad_below=None, decimals=None, empty="No data"):
    """One number. White while all is well; coloured only when it needs a look."""
    if bad_below is not None:
        thresholds = steps((None, CRITICAL), (bad_below, NEUTRAL))
    else:
        thresholds = steps(
            (None, NEUTRAL),
            *([(warn, WARNING)] if warn is not None else []),
            *([(bad, CRITICAL)] if bad is not None else []),
        )
    mappings = [
        {
            "type": "value",
            "options": {str(k): {"text": v, "index": i} for i, (k, v) in enumerate((words or {}).items())},
        }
    ]
    return {
        "type": "stat",
        "title": title,
        "description": description,
        "datasource": PROMETHEUS,
        "targets": targets(expr, instant=True),
        "options": {
            "colorMode": "value",
            "graphMode": "none",
            "justifyMode": "auto",
            "textMode": "value",
            "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False},
        },
        "fieldConfig": {
            "defaults": {
                "unit": unit,
                "thresholds": thresholds,
                "mappings": mappings if words else EMPTY,
                "noValue": empty,
                **({"decimals": decimals} if decimals is not None else {}),
            },
            "overrides": [],
        },
    }


def fixed(name, color):
    return {
        "matcher": {"id": "byName", "options": name},
        "properties": [{"id": "color", "value": {"mode": "fixed", "fixedColor": color}}],
    }


def lines(title, queries, description, unit="short", limit=None, colors=None, stacked=False, bars=False, maximum=None):
    """Change over time. Known series get fixed colours; limit draws the alert line."""
    names = list(queries) if isinstance(queries, dict) else []
    plain = bool(names) and not any("{{" in name for name in names)
    overrides = [fixed(name, color) for name, color in (colors or (zip(names, SERIES) if plain else ()))]
    custom = {
        "lineWidth": 0 if bars else 2,
        "fillOpacity": 80 if bars else 12 if stacked else 0,
        "showPoints": "never",
        "drawStyle": "bars" if bars else "line",
        "spanNulls": 120_000,
        "stacking": {"mode": "normal" if stacked or bars else "none"},
        "thresholdsStyle": {"mode": "dashed" if limit is not None else "off"},
    }
    return {
        "type": "timeseries",
        "title": title,
        "description": description,
        "datasource": PROMETHEUS,
        "targets": targets(queries),
        "options": {
            "legend": {"displayMode": "list", "placement": "bottom", "showLegend": True},
            "tooltip": {"mode": "multi", "sort": "desc"},
        },
        "fieldConfig": {
            "defaults": {
                "unit": unit,
                "min": 0,
                "color": {"mode": "palette-classic"},
                "custom": custom,
                **({"max": maximum} if maximum is not None else {}),
                **({"thresholds": steps((None, "transparent"), (limit, CRITICAL))} if limit is not None else {}),
            },
            "overrides": overrides,
        },
    }


def table(title, queries, description, columns, units=None, links=None, sort=None, empty="-"):
    """Instant values joined on their labels. columns: {field: heading}; others are hidden."""
    many = isinstance(queries, dict)
    overrides = [
        {"matcher": {"id": "byName", "options": columns.get(f, f)}, "properties": [{"id": "unit", "value": unit}]}
        for f, unit in (units or {}).items()
    ]
    overrides += [
        {"matcher": {"id": "byName", "options": columns.get(f, f)}, "properties": [{"id": "links", "value": [link]}]}
        for f, link in (links or {}).items()
    ]
    organize = {
        "id": "organize",
        "options": {"renameByName": columns, "indexByName": {f: i for i, f in enumerate(columns)}},
    }
    return {
        "type": "table",
        "title": title,
        "description": description,
        "datasource": PROMETHEUS,
        "targets": targets(queries, instant=True, table=True),
        "transformations": [
            *([{"id": "merge", "options": {}}] if many else []),
            {"id": "filterFieldsByName", "options": {"include": {"names": list(columns)}}},
            organize,
        ],
        "options": {
            "cellHeight": "sm",
            "showHeader": True,
            **({"sortBy": [{"displayName": columns[sort], "desc": sort != "severity"}]} if sort else {}),
        },
        "fieldConfig": {"defaults": {"noValue": empty, "custom": {"align": "auto", "minWidth": 80}}, "overrides": overrides},
    }


def logs(title, expr, description):
    return {
        "type": "logs",
        "title": title,
        "description": description,
        "datasource": LOKI,
        "targets": [{"refId": "A", "datasource": LOKI, "expr": expr, "maxLines": 200}],
        "options": {
            "showTime": True,
            "wrapLogMessage": True,
            "prettifyLogMessage": False,
            "enableLogDetails": True,
            "sortOrder": "Descending",
            "dedupStrategy": "none",
        },
    }


def note(text):
    return {"type": "text", "title": "", "transparent": True, "options": {"mode": "markdown", "content": text}}


def money():
    currency = {
        "name": "currency",
        "label": "Currency",
        "type": "query",
        "datasource": PROMETHEUS,
        "refresh": 1,
        "query": {"query": "label_values(jwallet_ledger_balance_minor, currency)", "refId": "currency"},
        "current": {"text": "USD", "value": "USD"},
        "includeAll": False,
        "multi": False,
    }
    board = Board("jwallet-money", "Money", "Is any money wrong, lost or late?", [currency])

    def open_money(metric, status=None):
        extra = f', status="{status}"' if status else ""
        return f'sum({metric}{{currency="$currency"{extra}}}) / 100 or vector(0)'

    board.heading("Is any money wrong?")
    board.add(
        stat(
            "Books",
            "max(abs(jwallet_ledger_imbalance_minor))",
            "Every debit has a credit, so all balances sum to exactly zero.",
            bad=1,
            words={0: "Balanced"},
        ),
        4,
        4,
    )
    board.add(
        stat(
            "Overdrawn accounts",
            "jwallet_ledger_negative_accounts",
            "Accounts below zero that must never be.",
            bad=1,
            words={0: "None"},
        ),
        4,
        4,
    )
    board.add(
        stat(
            "Differences",
            "sum(jwallet_recon_open_exceptions)",
            "Open reconciliation exceptions, ours against Stripe's.",
            warn=1,
            words={0: "None"},
        ),
        4,
        4,
    )
    board.add(
        stat(
            "Oldest unknown payment",
            'jwallet_card_attempts_oldest_seconds{status="UNKNOWN"}',
            "We asked Stripe to charge and do not know if it did.",
            unit="s",
            warn=600,
            bad=3600,
            words={0: "None"},
        ),
        4,
        4,
    )
    board.add(
        stat(
            "Oldest Stripe event",
            "jwallet_stripe_events_oldest_unapplied_seconds",
            "Stripe told us something and our books do not show it yet.",
            unit="s",
            warn=300,
            bad=1800,
            words={0: "None"},
        ),
        4,
        4,
    )
    board.add(
        stat(
            "Most overdue webhook",
            "jwallet_merchant_webhooks_oldest_due_seconds",
            "How late we are telling merchants.",
            unit="s",
            warn=300,
            words={0: "None"},
        ),
        4,
        4,
    )
    alerts = table(
        "Firing alerts",
        'max by (alertname, severity) (ALERTS{alertstate="firing", severity!="none"})',
        "What is wrong right now. The name opens its runbook.",
        {"severity": "Severity", "alertname": "Alert"},
        links={"alertname": {"title": "Open the alert", "url": "/alerting/list?search=${__value.raw}"}},
        sort="severity",
    )
    board.add(alerts, 8, 9)
    board.add(
        lines(
            "Unfinished card payments ($currency)",
            {
                status.capitalize().replace("_", " "): open_money("jwallet_card_attempts_open_minor", status)
                for status in ("PENDING", "UNKNOWN", "REQUIRES_ACTION", "AUTHORIZED", "CAPTURE_REQUESTED")
            },
            "Money between a buyer saying yes and a final answer.",
            unit="locale",
        ),
        16,
        9,
    )
    board.heading("Where the money is")
    board.add(
        lines(
            "Balances ($currency)",
            {
                name: f'abs(sum(jwallet_ledger_balance_minor{{currency="$currency", {selector}}})) / 100'
                for name, selector in (
                    ("Buyers' wallets", 'owner="wallet"'),
                    ("Merchants, available", 'owner="merchant", purpose="available"'),
                    ("Merchants, pending", 'owner="merchant", purpose="pending"'),
                    ("Merchants, held back", 'owner="merchant", purpose=~"held|reserve"'),
                    ("In Stripe, available", 'owner="platform", purpose="stripe_available"'),
                    ("In Stripe, pending", 'owner="platform", purpose="stripe_pending"'),
                    ("Our fees", 'owner="platform", purpose="fee_revenue"'),
                )
            },
            "Whose money the ledger holds.",
            unit="locale",
        ),
        12,
        9,
    )
    board.add(
        lines(
            "On its way ($currency)",
            {
                "Refunds waiting for Stripe": open_money("jwallet_refunds_pending_minor"),
                "Payouts not started": open_money("jwallet_payouts_open_minor", "PENDING"),
                "Payouts in transit": open_money("jwallet_payouts_open_minor", "TRANSFERRED"),
                "Payouts failed": open_money("jwallet_payouts_open_minor", "FAILED"),
            },
            "Money that has left one side and not reached the other.",
            unit="locale",
        ),
        12,
        9,
    )
    board.heading("Bank top-ups")
    board.add(
        lines(
            "Money from banks ($currency)",
            {
                "On its way": open_money("jwallet_bank_topups_on_their_way_minor"),
                "Usable already": open_money("jwallet_bank_advances_minor"),
                "Owed for returned top-ups": open_money("jwallet_wallet_debts_minor"),
            },
            "What is usable already is our risk until the bank pays.",
            unit="locale",
        ),
        12,
        8,
    )
    board.add(
        lines(
            "Bank top-ups that ended in the last 7 days",
            {
                "Arrived": 'jwallet_bank_topups_recent{result="cleared"}',
                "Came back": 'jwallet_bank_topups_recent{result="returned"}',
            },
            "A few come back. More than one in twenty is abuse or a broken bank.",
        ),
        12,
        8,
    )
    board.heading("Is anyone checking?")
    board.add(
        lines(
            "Card payments finished in the last 15 minutes",
            {
                "Captured": 'jwallet_card_attempts_recent{status="CAPTURED"}',
                "Declined": 'jwallet_card_attempts_recent{status="DECLINED"}',
                "Canceled": 'jwallet_card_attempts_recent{status="CANCELED"}',
                "Failed": 'jwallet_card_attempts_recent{status="FAILED"}',
            },
            "Declines are normal; a sudden change in their share is not.",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Time since the last finished check",
            {
                "Our own books": 'time() - jwallet_recon_last_success_timestamp_seconds{run_type="ledger_integrity"}',
                "Us against Stripe": 'time() - jwallet_recon_last_success_timestamp_seconds{run_type="stripe_match"}',
            },
            "Reconciliation runs every hour. The dashed line is when the alert fires.",
            unit="s",
            limit=10_800,
        ),
        8,
        8,
    )
    board.add(
        table(
            "Unexplained differences",
            {
                "": "sum by (kind, source) (jwallet_recon_open_exceptions) > 0",
                "m": "sum by (kind, source) (jwallet_recon_open_exceptions_minor) / 100",
            },
            "Rows a person needs to explain in the ops console.",
            {"kind": "Kind", "source": "Source", "Value #A": "Rows", "Value #B": "Amount"},
            sort="Value #A",
        ),
        8,
        8,
    )
    return board


API = 'service="edge-api"'
HTTP = "jwallet_http_request_duration_seconds"


def quantiles(metric, selector):
    return {
        f"p{q}": f"histogram_quantile(0.{q}, sum by (le) (rate({metric}_bucket{{{selector}}}[5m])))"
        for q in (50, 95, 99)
    }


def services():
    board = Board("jwallet-services", "Services", "Are buyers and merchants being served well?")
    board.heading("Share of this month's error budget left")
    for slo, title, text in (
        ("api", "API answers", "Target: 99.9% of API requests do not fail on our side."),
        ("payments", "Payments under a second", "Target: 99% of approved payments are answered within a second."),
        (
            "stripe",
            "Stripe events within a minute",
            "Target: 99.5% of the time no Stripe event waits longer than a minute.",
        ),
        ("webhooks", "Webhooks on time", "Target: 99% of the time no merchant webhook is over a minute late."),
    ):
        board.add(
            stat(
                title,
                f'clamp_min(1 - avg_over_time(jwallet:slo_errors:ratio5m{{slo="{slo}"}}[30d]) / on (slo) jwallet:slo_budget:ratio, 0)',
                text + " At zero, stop shipping features and fix it.",
                unit="percentunit",
                bad_below=0.25,
                decimals=0,
            ),
            6,
            4,
        )
    board.heading("API")
    board.add(
        lines(
            "Requests",
            {
                o.capitalize(): f'sum(rate({HTTP}_count{{{API}, outcome="{o}"}}[5m])) or vector(0)'
                for o in ("ok", "rejected", "error")
            },
            "Rejected is our no (bad input, no money). Error is our failure.",
            unit="reqps",
            colors=(("Ok", SERIES[0]), ("Rejected", SERIES[3]), ("Error", CRITICAL)),
        ),
        8,
        8,
    )
    board.add(lines("Response time", quantiles(HTTP, API), "All API requests.", unit="s"), 8, 8)
    board.add(
        lines(
            "Approving a payment",
            quantiles(HTTP, 'route="/graphql approveOrder"'),
            "The moment a buyer waits for. The target is one second.",
            unit="s",
            limit=1,
        ),
        8,
        8,
    )
    board.add(
        table(
            "Routes",
            {
                "": f"sum by (route) (rate({HTTP}_count{{{API}}}[$__range])) * 60",
                "e": f'sum by (route) (increase({HTTP}_count{{{API}, outcome="error"}}[$__range]))',
                "p": f"histogram_quantile(0.95, sum by (le, route) (rate({HTTP}_bucket{{{API}}}[$__range])))",
            },
            "Over the time range shown above.",
            {"route": "Route", "Value #A": "Per minute", "Value #B": "Errors", "Value #C": "p95"},
            units={"Value #C": "s", "Value #B": "short", "Value #A": "short"},
            sort="Value #C",
        ),
        24,
        9,
    )
    board.heading("Behind the API")
    board.add(
        lines(
            "Slowest core calls (p95)",
            {
                "{{rpc}}": "topk(8, histogram_quantile(0.95, sum by (le, rpc) (rate(jwallet_grpc_server_duration_seconds_bucket[5m]))) > 0)"
            },
            "Core decides and records every movement of money.",
            unit="s",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Calls to Stripe",
            {
                o.capitalize(): f'sum(rate(jwallet_stripe_request_duration_seconds_count{{outcome="{o}"}}[5m])) or vector(0)'
                for o in ("ok", "declined", "transient", "refused")
            },
            "Transient calls are retried; refused ones are our bug.",
            unit="reqps",
            colors=(("Ok", SERIES[0]), ("Declined", SERIES[3]), ("Transient", SERIES[1]), ("Refused", CRITICAL)),
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Webhooks to merchants",
            {
                "Delivered": 'sum(rate(jwallet_merchant_webhook_attempt_duration_seconds_count{outcome="delivered"}[5m])) or vector(0)',
                "Failed": 'sum(rate(jwallet_merchant_webhook_attempt_duration_seconds_count{outcome="failed"}[5m])) or vector(0)',
            },
            "Failures here are usually the merchant's server; they are retried.",
            unit="reqps",
        ),
        8,
        8,
    )
    board.add(
        logs(
            "Errors",
            '{level="error", service!~"temporal.*|cockroach|kafka.*|loki|tempo|alloy|grafana|prometheus|alertmanager"}'
            ' | json | line_format "{{.service}}  {{.event}}  {{.message}}"',
            "Newest first. Open a line, then its trace.",
        ),
        24,
        10,
    )
    return board


def payment():
    box = {
        "name": "id",
        "label": "Order, payment attempt, refund, payout or Stripe id",
        "type": "textbox",
        "query": "paste-an-id",
        "current": {"text": "paste-an-id", "value": "paste-an-id"},
    }
    board = Board(
        "jwallet-payment",
        "Find a payment",
        "Everything every service did for one payment",
        [box],
        refresh="",
        since="now-24h",
    )
    board.add(
        note(
            "Paste an id above. Each row is one request or background job that touched it; open one to see every step in every "
            "service, and how long it took. Traces are kept for three days and logs for seven."
        ),
        24,
        2,
    )
    fields = (
        "order_id",
        "attempt_id",
        "payment_id",
        "payment_intent_id",
        "refund_id",
        "payout_id",
        "dispute_id",
        "stripe_event_id",
        "event_id",
    )
    query = "{ " + " || ".join(f'span.jwallet.{field} = "$id"' for field in fields) + " }"
    board.add(
        {
            "type": "table",
            "title": "What happened",
            "description": "Traces that mention the id.",
            "datasource": TEMPO,
            "targets": [
                {
                    "refId": "A",
                    "datasource": TEMPO,
                    "queryType": "traceql",
                    "query": query,
                    "limit": 50,
                    "tableType": "traces",
                }
            ],
            "options": {"cellHeight": "sm", "sortBy": [{"displayName": "Start time", "desc": False}]},
            "fieldConfig": {"defaults": {"noValue": "Nothing found"}, "overrides": []},
        },
        24,
        10,
    )
    board.add(
        logs("What the services said", '{service=~".+", service!~"grafana|loki"} |= "$id"', "Every log line that mentions the id."), 24, 14
    )
    return board


def infrastructure():
    board = Board("jwallet-infrastructure", "Infrastructure", "The machinery under the services")
    board.heading("Services")
    up = lines(
        "Up",
        {"{{service}}": 'max by (service) (up{job="jwallet"})'},
        "A gap means the service did not answer its metrics port.",
    )
    up.update(
        type="state-timeline",
        options={"mergeValues": True, "showValue": "never", "rowHeight": 0.8, "legend": {"showLegend": False}},
    )
    up["fieldConfig"] = {
        "defaults": {
            "custom": {"fillOpacity": 90, "lineWidth": 0},
            "color": {"mode": "thresholds"},
            "thresholds": steps((None, CRITICAL), (1, "#5a5f66")),
            "mappings": [
                {"type": "value", "options": {"0": {"text": "Down", "index": 0}, "1": {"text": "Up", "index": 1}}}
            ],
        },
        "overrides": [],
    }
    board.add(up, 16, 11)
    board.add(
        lines(
            "Error log lines",
            {"{{service}}": "sum by (service) (increase(jwallet_log_events_total[5m])) > 0"},
            "Per five minutes.",
            limit=20,
        ),
        8,
        11,
    )
    board.heading("Database")
    board.add(
        lines(
            "Statement time",
            quantiles("sql_service_latency", 'job="cockroach"'),
            "As CockroachDB measures it.",
            unit="ns",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "CPU used",
            {"CockroachDB": "max(sys_cpu_combined_percent_normalized)"},
            "Of the whole machine. This is what limits payments per second.",
            unit="percentunit",
            maximum=1,
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Waiting for a connection",
            {"{{service}}": "sum by (service) (jwallet_db_pool_waiting) > 0"},
            "Threads queueing for the pool.",
        ),
        8,
        8,
    )
    board.heading("The reports' copy")
    board.add(
        lines(
            "ClickHouse behind the ledger",
            {"Behind": "time() - max(jwallet_reports_feed_moment_seconds)"},
            "Reports add what is missing from CockroachDB, so they are exact all the same.",
            unit="s",
            limit=120,
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Where reports came from",
            {"{{source}} {{reason}}": "sum by (source, reason) (rate(jwallet_reports_answered_total[5m]))"},
            "From CockroachDB when ClickHouse is behind, resting after a failure, or has not got the shop yet.",
            unit="ops",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Shops that differed",
            {"Loaded again": "sum(increase(jwallet_reports_feed_differences_total[1h]))"},
            "Each shop's copy is held against the ledger's balances. This should stay at zero.",
        ),
        8,
        8,
    )
    board.heading("Between services (Kubernetes only)")
    inside = 'reporter="destination", destination_workload_namespace="jwallet"'
    board.add(
        lines(
            "Data between services",
            {
                "Encrypted": "sum(rate(istio_tcp_received_bytes_total{%s, "
                'connection_security_policy="mutual_tls"}[5m]))' % inside,
                "Readable": "sum(rate(istio_tcp_received_bytes_total{%s, "
                'connection_security_policy!="mutual_tls"}[5m])) or vector(0)' % inside,
            },
            "Every connection should be encrypted, with a certificate at both ends.",
            unit="Bps",
            colors=(("Encrypted", SERIES[0]), ("Readable", CRITICAL)),
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Refused",
            {
                "{{source_workload}} to {{destination_workload}}": "sum by (source_workload, destination_workload) "
                '(increase(istio_tcp_connections_failed_total{%s, response_flags="DENY"}[5m])) > 0' % inside
            },
            "Calls that a service may not make, per five minutes.",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Busiest callers",
            {
                "{{source_workload}} to {{destination_workload}}": "topk(8, sum by (source_workload, "
                "destination_workload) (rate(istio_tcp_received_bytes_total{%s}[5m])))" % inside
            },
            "Data sent, by who sends it to whom.",
            unit="Bps",
        ),
        8,
        8,
    )
    board.heading("Events and background work")
    board.add(
        lines(
            "Events leaving the database",
            {"Behind": "max(changefeed_max_behind_nanos) / 1e9"},
            "How far the changefeeds are behind.",
            unit="s",
            limit=300,
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Messages waiting", {"{{service}}": "sum by (service) (jwallet_kafka_consumer_lag)"}, "Kafka consumer lag."
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Workflows",
            {
                "Finished": "sum(rate(temporal_workflow_completed_total[5m])) or vector(0)",
                "Failed": "sum(rate(temporal_workflow_failed_total[5m])) or vector(0)",
            },
            "Payments, refunds, payouts and Stripe events run as workflows.",
            unit="ops",
            colors=(("Finished", SERIES[0]), ("Failed", CRITICAL)),
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Loops",
            {"{{loop}}": "time() - jwallet_loop_last_success_timestamp_seconds"},
            "Time since each background loop finished a pass.",
            unit="s",
            limit=900,
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Conflicts retried",
            {"{{service}}": "sum by (service) (rate(jwallet_db_transaction_retries_total[5m])) > 0"},
            "Two payments touched the same balance and one tried again.",
            unit="ops",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Traces sent",
            {
                "Sent": "sum(rate(otelcol_exporter_sent_spans_total[5m]))",
                "Lost": "sum(rate(otelcol_exporter_send_failed_spans_total[5m])) or vector(0)",
            },
            "Monitoring watching itself.",
            unit="ops",
            colors=(("Sent", SERIES[0]), ("Lost", CRITICAL)),
        ),
        8,
        8,
    )
    board.heading("Workers that follow their queues (Kubernetes, components/autoscale)")
    board.add(
        lines(
            "Workers",
            {"{{service}}": 'count by (service) (up{service=~"webhook-dispatcher|webhook-delivery|mail-consumer"} == 1)'},
            "How many of each are running.",
        ),
        12,
        8,
    )
    board.add(
        lines(
            "Waiting for them",
            {"{{scaledObject}}": 'sum by (scaledObject) (keda_scaler_metrics_value{metric!="composite-metric"})'},
            "Messages in Kafka for the two that read events, webhooks due for the one that sends them.",
        ),
        12,
        8,
    )
    return board


def fraud():
    board = Board("jwallet-fraud", "Fraud", "Is somebody stealing, and are we stopping the right people?")
    flink = "flink_taskmanager_job_task_operator"
    board.heading("Every payment, by itself")
    board.add(
        stat(
            "Longest wait for a decision",
            "max(jwallet_fraud_reviews_oldest_seconds)",
            "Somebody's money waits until a person has looked.",
            unit="s",
            warn=3600,
            bad=14400,
            words={0: "None"},
        ),
        6,
        8,
    )
    board.add(
        lines(
            "Stopped or kept waiting",
            {"{{operation}}, {{action}}": 'sum by (operation, action) (rate(jwallet_risk_check_duration_seconds_count{action!="ALLOW"}[5m])) * 60'},
            "A minute, by what people tried to do.",
        ),
        9,
        8,
    )
    board.add(
        lines(
            "Time a check takes",
            {
                "Half": "histogram_quantile(0.5, sum by (le) (rate(jwallet_risk_check_duration_seconds_bucket[5m])))",
                "95 of 100": "histogram_quantile(0.95, sum by (le) (rate(jwallet_risk_check_duration_seconds_bucket[5m])))",
            },
            "Part of every payment, so it has to be short.",
            unit="s",
        ),
        9,
        8,
    )
    board.heading("Across everybody's payments (Flink)")
    board.add(
        stat(
            "Last saved its place",
            "time() - max(flink_jobmanager_job_lastCheckpointCompletedTimestamp) / 1000",
            "After a crash it goes on from there. Every ten seconds while all is well.",
            unit="s",
            warn=60,
            bad=300,
        ),
        6,
        8,
    )
    board.add(
        lines(
            "Found",
            {"{{pattern}}": "sum by (pattern) (increase(jwallet_risk_findings_total[5m])) > 0"},
            "In five minutes. The same one counts again whenever more belongs to it.",
        ),
        9,
        8,
    )
    board.add(
        lines(
            "Checks read",
            {"Read": f'sum(rate({flink}_numRecordsOut{{operator_name=~"Source.*"}}[1m]))'},
            "Card payments and transfers a second, on their way through the patterns.",
        ),
        9,
        8,
    )
    board.add(
        lines(
            "Waiting to be read",
            {
                "By Flink": f"max({flink}_KafkaSourceReader_KafkaConsumer_records_lag_max)",
                "By core": 'sum(jwallet_kafka_consumer_lag{service="core-fraud-findings"})',
            },
            "Messages in Kafka. Close to zero, or a thief has time.",
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Left out",
            {
                "Could not be read": f"sum(increase({flink}_unreadable[5m]))",
                "Too old to matter": f"sum(increase({flink}_too_late[5m]))",
            },
            "Checks no pattern has seen.",
            colors=(("Could not be read", CRITICAL), ("Too old to matter", SERIES[0])),
        ),
        8,
        8,
    )
    board.add(
        lines(
            "Restarts",
            {"Restarts": "max(flink_jobmanager_job_numRestarts)"},
            "Since the job manager started. After each one it goes on where it was.",
        ),
        8,
        8,
    )
    return board


def processor():
    service = {
        "name": "service",
        "label": "Service",
        "type": "custom",
        "query": ",".join(PROFILED),
        "options": [{"text": name, "value": name, "selected": name == "core"} for name in PROFILED],
        "current": {"text": "core", "value": "core"},
        "includeAll": False,
        "multi": False,
    }
    board = Board("jwallet-processor", "Processor time", "Which lines of code use the processor?", [service], since="now-30m")

    def ask(selector, group_by=None):
        return {
            "refId": "A",
            "datasource": PYROSCOPE,
            "profileTypeId": CPU,
            "labelSelector": selector,
            "groupBy": [group_by] if group_by else [],
            "queryType": "metrics" if group_by else "profile",
            **({"limit": 12} if group_by else {"maxNodes": 16_384}),
        }

    def used(title, selector, group_by, description, below=False):
        panel = lines(title, {}, description, unit="percentunit", stacked=True)
        panel.update(datasource=PYROSCOPE, targets=[ask(selector, group_by)])
        if below:
            panel["options"]["legend"] = {
                "displayMode": "table",
                "placement": "bottom",
                "showLegend": True,
                "calcs": ["mean"],
                "sortBy": "Mean",
                "sortDesc": True,
            }
        return panel

    board.add(used("By service", "{}", "service_name", "One core is one processor, all the time. Python and the website are not in here."), 24, 8)
    board.heading("Line by line")
    board.add(
        {
            "type": "flamegraph",
            "title": "$service",
            "description": "The wider, the more time. Click a box to look inside it. GRPC::Core::Call#run_batch is mostly waiting.",
            "datasource": PYROSCOPE,
            "targets": [ask('{service_name="$service"}')],
        },
        24,
        20,
    )
    board.heading("The database, by statement")
    board.add(
        used(
            "Statements",
            '{service_name="cockroach", statement!=""}',
            "statement",
            "Values are taken out. What the database does for itself, such as tidying its files, is not in here.",
            below=True,
        ),
        24,
        14,
    )
    return board


def releases():
    board = Board("jwallet-releases", "Releases", "Is the new version worse than the one it replaces?", refresh="15s", since="now-1h")
    board.heading("The release that is going on")
    verdict = {0: "Too quiet to tell", 1: "No worse", 2: "Stop"}
    for service, title in (("core", "Core"), ("edge-api", "API")):
        board.add(
            stat(title, f'jwallet:release_verdict{{service="{service}"}}', "What Argo Rollouts is told every 15 seconds.", words=verdict, bad=2, empty="No release"),
            6,
            4,
        )
        board.add(
            stat(
                f"{title}: new version's share",
                f'sum(rate(jwallet:release_counter:calls{{service="{service}", track="canary"}}[1m])) / sum(rate(jwallet:release_counter:calls{{service="{service}"}}[1m]))',
                "Of the calls answered in the last minute.",
                unit="percentunit",
                decimals=1,
                empty="No release",
            ),
            6,
            4,
        )
    board.add(
        table(
            "Reasons to stop",
            {"": "jwallet:release_problem"},
            "Empty while the new version is no worse. For requests, the number is how much larger its share is.",
            {"service": "Service", "reason": "What is worse", "Value": "By"},
            units={"Value": "percentunit"},
            sort="Value",
        ),
        24,
        6,
    )
    for service, title in (("core", "Core"), ("edge-api", "API")):
        board.heading(f"{title}, old version and new")
        for kind, name, text in (
            ("failed", "Failed", "Our failures."),
            ("refused", "Refused", "Our no. A version that refuses good payments shows up only here."),
            ("over 0.25 s", "Slower than 250 ms", "Share of calls."),
        ):
            share = f'jwallet:release_share:recent{{service="{service}", op="everything", kind="{kind}", track="%s"}}'
            board.add(
                lines(
                    name,
                    {"Old": share % "stable", "New": share % "canary"},
                    text + " Counted since the new version appeared; after 7 minutes a call counts half.",
                    unit="percentunit",
                    colors=(("Old", SERIES[0]), ("New", SERIES[1])),
                ),
                8,
                8,
            )
    return board


def main():
    stale = []
    for name, board in (
        ("money", money()),
        ("services", services()),
        ("payment", payment()),
        ("infrastructure", infrastructure()),
        ("fraud", fraud()),
        ("processor", processor()),
        ("releases", releases()),
    ):
        path, text = OUT / f"{name}.json", board.json()
        if "--check" not in sys.argv:
            path.write_text(text)
        elif not path.exists() or path.read_text() != text:
            stale.append(path.name)
    if stale:
        sys.exit(f"stale dashboards: {', '.join(stale)}; run python3 observability/grafana/build.py")


if __name__ == "__main__":
    main()
