#!/usr/bin/env bash
# Checks everything in observability/ without starting the stack. Needs Docker.
set -euo pipefail
cd "$(dirname "$0")/.."

compose=deploy/compose/docker-compose.observability.yml
image() { sed -n "s|^ *image: \($1:.*\)|\1|p" "${compose}"; }
run() { docker run --rm -v "${PWD}/observability:/o:ro" "$@"; }

echo "== alert rules and their tests"
run --entrypoint promtool "$(image prom/prometheus)" check rules /o/prometheus/rules/money.yml /o/prometheus/rules/platform.yml /o/prometheus/rules/service-targets.yml /o/prometheus/rules/releases.yml
run --entrypoint promtool "$(image prom/prometheus)" test rules /o/prometheus/tests/alerts.test.yml /o/prometheus/tests/releases.test.yml
for config in compose kubernetes; do
  run --entrypoint promtool "$(image prom/prometheus)" check config --syntax-only "/o/prometheus/prometheus.${config}.yml"
done

echo "== alertmanager, loki, tempo, alloy"
for config in observability/alertmanager/*.yml; do
  run --entrypoint amtool "$(image prom/alertmanager)" check-config "/o/alertmanager/$(basename "${config}")"
done
run "$(image grafana/loki)" -config.file=/o/loki/loki.yml -verify-config
run "$(image grafana/tempo)" -config.file=/o/tempo/tempo.yml -config.verify=true
for file in $(cd observability && find alloy -name '*.alloy'); do
  run "$(image grafana/alloy)" fmt --test "/o/${file}"
done

echo "== dashboards match grafana/build.py"
python3 observability/grafana/build.py --check

echo "== the table of processor time adds up"
python3 observability/profile_test.py

echo "== every alert has a runbook entry"
python3 - <<'PY'
import pathlib, re, sys
missing = []
for rules in pathlib.Path("observability/prometheus/rules").glob("*.yml"):
    for block in re.split(r"- alert: ", rules.read_text())[1:]:
        name = block.split("\n", 1)[0].strip()
        url = re.search(r"runbook_url: \S+/docs/runbooks/([\w-]+\.md)#(\S+)", block)
        page = pathlib.Path("docs/runbooks", url[1]) if url else None
        if not (page and page.exists() and url[2] == name.lower() and f"## {name}\n" in page.read_text()):
            missing.append(name)
sys.exit(f"no runbook entry: {', '.join(sorted(set(missing)))}" if missing else 0)
PY
echo "all good"
