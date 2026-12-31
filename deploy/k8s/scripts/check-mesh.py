#!/usr/bin/env python3
"""Checks, without a cluster, that components/mesh covers every service of every overlay, and components/vault every login.

    deploy/k8s/scripts/check-mesh.py            needs kubectl and PyYAML

It reads overlays/ and, on top of overlays/public-fake, components/waypoint. It fails when
  - a pod has no service account of its own: it could not prove who it is
  - something that runs names no namespace: it would start in "default", outside the mesh
  - a port that a Service offers has no rule: nobody could call it
  - a rule names a caller that does not exist
  - a service that may call the database has no way to get a login for it (components/vault)
  - the waypoint lets other callers through to a service than the service's own rules do
  - a route sends calls to a service that the waypoint would forget while its share is 0
"""

import subprocess
import sys
import tempfile
from pathlib import Path

import yaml

K8S = Path(__file__).resolve().parent.parent
NAME = "app.kubernetes.io/name"
RUNS_PODS = {"Deployment", "StatefulSet", "DaemonSet", "Job", "Rollout"}
# Callers outside our namespace.
OUTSIDE = {"kube-system/traefik", "keda/keda-operator"}


def render(directory: Path) -> list[dict]:
    text = subprocess.run(["kubectl", "kustomize", str(directory)], check=True, capture_output=True, text=True).stdout
    return [doc for doc in yaml.safe_load_all(text) if doc]


def of(docs: list[dict], *kinds: str) -> list[dict]:
    return [d for d in docs if d["kind"] in kinds]


def pods(docs: list[dict]) -> dict[str, dict]:
    return {d["metadata"]["name"]: d["spec"]["template"] for d in of(docs, *RUNS_PODS) if "template" in d["spec"]}


def callers(policies: list[dict]) -> set[str]:
    return {
        account
        for policy in policies
        for rule in policy["spec"].get("rules", [])
        for source in rule.get("from", [])
        for account in source["source"].get("serviceAccounts", [])
    }


def waypoint_problems(docs: list[dict]) -> list[str]:
    """Services behind a waypoint are guarded twice, there and at the pod, and both lists must agree."""
    found = []
    waypoints = {d["metadata"]["name"] for d in of(docs, "Gateway")}
    policies = of(docs, "AuthorizationPolicy")
    for service in of(docs, "Service"):
        name = service["metadata"]["name"]
        waypoint = service["metadata"].get("labels", {}).get("istio.io/use-waypoint")
        if not waypoint:
            continue
        if waypoint not in waypoints:
            found.append(f"{name}: goes through waypoint {waypoint}, which does not exist")
        guards = [p for p in policies if any(t["name"] == name for t in p["spec"].get("targetRefs", []))]
        if guards and not any(p["spec"].get("rules") for p in guards):
            continue  # nobody may call this address, only routes lead there
        there = callers(guards)
        here = callers([p for p in policies if p["spec"].get("selector", {}).get("matchLabels", {}).get(NAME) == name])
        if there != here - {waypoint}:
            found.append(
                f"{name}: the waypoint and the pod disagree about {', '.join(sorted(there ^ (here - {waypoint})))}"
            )
        if waypoint not in here:
            found.append(f"{name}: does not let its waypoint in")
    behind = {
        d["metadata"]["name"]
        for d in of(docs, "Service")
        if d["metadata"].get("labels", {}).get("istio.io/use-waypoint")
    }
    for route in of(docs, "HTTPRoute", "GRPCRoute"):
        for target in [t for rule in route["spec"]["rules"] for t in rule.get("backendRefs", [])]:
            if target["name"] not in behind:
                found.append(f"{target['name']}: a route leads there, but it has no istio.io/use-waypoint label")
    return found


def login_problems(docs: list[dict], logins: set[str]) -> list[str]:
    """Whoever may call the database needs a role in Vault, a token to show it, and to be let through to it."""
    allowed = {}
    for policy in of(docs, "AuthorizationPolicy"):
        for rule in policy["spec"].get("rules", []):
            for port in (p for to in rule.get("to", []) for p in to["operation"].get("ports", [])):
                allowed.setdefault((policy["metadata"]["name"], port), set()).update(callers([{"spec": {"rules": [rule]}}]))
    services = allowed.get(("cockroach", "26257"), set()) - {"cockroach", "cockroach-init", "vault"}
    found = [f"{name}: may call the database but not Vault" for name in services - allowed.get(("vault", "8200"), set())]
    found += [f"{name}: has no line in components/vault/logins.txt" for name in services - logins]
    for name, template in pods(docs).items():
        mounts = {m["mountPath"] for c in template["spec"]["containers"] for m in c.get("volumeMounts", [])}
        if name in services and "/var/run/secrets/vault" not in mounts:
            found.append(f"{name}: has no token for Vault (the list in components/vault/kustomization.yaml)")
    return sorted(found)


def with_waypoint() -> list[dict]:
    with tempfile.TemporaryDirectory(dir=K8S / "overlays", prefix=".check-") as directory:
        Path(directory, "kustomization.yaml").write_text(
            yaml.safe_dump({"resources": ["../public-fake"], "components": ["../../components/waypoint"]})
        )
        return render(Path(directory))


def port_number(port: dict, template: dict) -> int:
    target = port.get("targetPort", port["port"])
    named = {p.get("name"): p["containerPort"] for c in template["spec"]["containers"] for p in c.get("ports", [])}
    return named.get(target, target)


def problems_in(docs: list[dict]) -> list[str]:
    found = []
    accounts = {d["metadata"]["name"] for d in of(docs, "ServiceAccount")}
    policies = of(docs, "AuthorizationPolicy")
    if not any(p["spec"] == {} for p in policies):
        found.append("nothing refuses what is not listed (an AuthorizationPolicy with an empty spec)")
    if not any(p["spec"] == {"mtls": {"mode": "STRICT"}} for p in of(docs, "PeerAuthentication")):
        found.append("nothing refuses connections that are not encrypted")

    allowed: dict[str, set[int]] = {}
    for policy in policies:
        name = policy["spec"].get("selector", {}).get("matchLabels", {}).get(NAME)
        for rule in policy["spec"].get("rules", []) if "targetRefs" not in policy["spec"] else []:
            for to in rule.get("to", []):
                allowed.setdefault(name, set()).update(map(int, to["operation"]["ports"]))

    for doc in of(docs, *RUNS_PODS, "ServiceAccount"):
        if "namespace" not in doc["metadata"]:
            found.append(f"{doc['kind']} {doc['metadata']['name']} names no namespace")

    for name, template in pods(docs).items():
        account = template["spec"].get("serviceAccountName")
        label = template["metadata"]["labels"].get(NAME)
        if account != label:
            found.append(f"{name}: its service account is {account}, not {label}")
        elif account not in accounts:
            found.append(f"{name}: service account {account} is not made anywhere")
        for service in of(docs, "Service"):
            selector = service["spec"].get("selector", {})
            if not selector.items() <= template["metadata"]["labels"].items():
                continue
            # kafka-headless only gives the broker a name; it reaches its own controller on localhost.
            for port in service["spec"]["ports"]:
                number = port_number(port, template)
                if port.get("name") != "controller" and number not in allowed.get(label, set()):
                    found.append(f"{name}: no rule says who may call port {number}")
    return found + waypoint_problems(docs)


def main() -> int:
    overlays = {d.name: render(d) for d in sorted((K8S / "overlays").iterdir()) if (d / "kustomization.yaml").exists()}
    if not any(of(docs, "Gateway") for docs in overlays.values()):
        overlays["public-fake with components/waypoint"] = with_waypoint()
    known = (
        {d["metadata"]["name"] for docs in overlays.values() for d in of(docs, "ServiceAccount")}
        | {d["metadata"]["name"] for d in of(render(K8S / "components/loadgen"), "ServiceAccount")}
        | {d["metadata"]["name"] for docs in overlays.values() for d in of(docs, "Gateway")}
        | OUTSIDE
    )
    lines = (K8S / "components/vault/logins.txt").read_text().splitlines()
    logins = {line.split()[0] for line in lines if line and not line.startswith("#")}
    failed = False
    for name, docs in overlays.items():
        meshed = any(
            d["metadata"].get("labels", {}).get("istio.io/dataplane-mode") == "ambient" for d in of(docs, "Namespace")
        )
        found = problems_in(docs) if meshed else ["not in the mesh: add components/mesh"]
        found += login_problems(docs, logins)
        found += [
            f"a rule names {who}, which does not exist"
            for who in sorted(callers(of(docs, "AuthorizationPolicy")) - known)
        ]
        print(f"{name}: {len(pods(docs))} services, " + ("all covered" if not found else "PROBLEMS"))
        for problem in found:
            print(f"  {problem}")
        failed |= bool(found)
    return failed


if __name__ == "__main__":
    sys.exit(main())
