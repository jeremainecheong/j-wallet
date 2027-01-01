#!/usr/bin/env python3
"""Attacks the encryption between services on a running cluster (deploy/k8s/components/mesh).

    make mesh-drill        or  uv run --with pyyaml test/mesh/drill.py [--namespace jwallet]

Starts throwaway pods and takes them away again. They hold no data and serve nobody, so it is safe next to
traffic. It checks three things:

1. Who may call whom. A pod with the identity of each service tries every port of every service, by pod
   address, and must get through exactly where the access rules say so.
2. Outsiders. The same from a pod outside the mesh, and from one that is in it with the name edge-api but in
   another namespace. Both carry a label that core's NetworkPolicy lets in, so only the mesh stops them.
3. The wire. A listener on every machine reads what passes between pods while a marker is sent to the database.
   It must see the outsider's marker, which shows that it can listen, and not the one sent in the mesh.
"""

import argparse
import json
import subprocess
import sys
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from itertools import batched
from time import sleep

NAME = "app.kubernetes.io/name"
OTHER = "mesh-drill"
PATIENCE = 2.0

# Connects to each address and waits. A refused connection is closed at once; one that is let through stays
# open, because the service waits for us to speak first, or speaks itself.
PROBE = """
import json, socket, sys, time
from concurrent.futures import ThreadPoolExecutor
def reach(target):
    host, port = target
    try:
        with socket.create_connection((host, port), timeout=%(patience)s) as s:
            s.settimeout(%(patience)s)
            return "open" if s.recv(1) else "refused"
    except TimeoutError:
        return "open" if "s" in locals() else "refused"
    except OSError:
        return "refused"
targets = json.load(sys.stdin)
# A new identity needs a moment to get its certificate, and until then connections hang, which looks like
# "open". Everybody is refused somewhere, so wait for the first refusal.
until = time.monotonic() + 30
while time.monotonic() < until and all(reach(t) == "open" for t in targets[:3]):
    pass
with ThreadPoolExecutor(32) as pool:
    print(json.dumps(list(pool.map(reach, targets))))
"""
SAY = """
import socket, sys
if sys.argv[3:]:  # in the open: nobody has to accept a datagram for it to be on the wire
    socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(sys.argv[2].encode(), (sys.argv[1], 26257))
    sys.exit()
try:
    with socket.create_connection((sys.argv[1], 26257), timeout=3) as s:
        for _ in range(5):
            s.sendall(sys.argv[2].encode())
except OSError:
    pass
"""
LISTEN = """
import socket, sys, time
words = {w: 0 for w in sys.argv[2:]}
s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.ntohs(3))
s.settimeout(0.5)
packets = tunnel = 0
print("listening", flush=True)
end = time.monotonic() + float(sys.argv[1])
while time.monotonic() < end:
    try:
        data = s.recv(65535)
    except TimeoutError:
        continue
    packets += 1
    tunnel += b"\\x3a\\xa0" in data[34:38]  # port 15008
    for w in words:
        words[w] += w.encode() in data
print(packets, tunnel, *words.values())
"""


def kubectl(*args: str, stdin: str | None = None) -> str:
    done = subprocess.run(["kubectl", *args], input=stdin, capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"kubectl {' '.join(args[:6])}: {done.stderr.strip()}")
    return done.stdout


def pod(name: str, namespace: str, account: str, image: str, **extra: object) -> dict:
    listens = extra.pop("listens", False)
    rights = (
        {"runAsUser": 0, "capabilities": {"drop": ["ALL"], "add": ["NET_RAW"]}}
        if listens
        else {
            "runAsNonRoot": True,
            "runAsUser": 10001,
            "allowPrivilegeEscalation": False,
            "capabilities": {"drop": ["ALL"]},
        }
    )
    return {
        "apiVersion": "v1",
        "kind": "Pod",
        "metadata": {
            "name": name,
            "namespace": namespace,
            # The label of the load generator: core's NetworkPolicy lets it in and no Service sends it traffic.
            "labels": {NAME: "loadgen", "jwallet.dev/drill": "mesh", **extra.pop("labels", {})},
        },
        "spec": {
            "serviceAccountName": account,
            "automountServiceAccountToken": False,
            "enableServiceLinks": False,
            "terminationGracePeriodSeconds": 0,
            "containers": [
                {
                    "name": "drill",
                    "image": image,
                    "imagePullPolicy": "IfNotPresent",
                    "command": ["sleep", "900"],
                    "securityContext": rights,
                    "resources": {"requests": {"cpu": "5m", "memory": "16Mi"}, "limits": {"memory": "128Mi"}},
                }
            ],
            **extra,
        },
    }


class Rules:
    """The access rules as the cluster has them."""

    def __init__(self, namespace: str) -> None:
        self.namespace = namespace
        policies = json.loads(kubectl("-n", namespace, "get", "authorizationpolicies.security.istio.io", "-o", "json"))[
            "items"
        ]
        self.rules = [
            (policy["spec"].get("selector", {}).get("matchLabels", {}).get(NAME), rule)
            for policy in policies
            # Rules of a waypoint name a Service, not pods. The drill calls the pods themselves.
            if "targetRefs" not in policy["spec"]
            for rule in policy["spec"].get("rules", [])
        ]

    def ports(self, service: str) -> set[int]:
        return {
            int(p)
            for name, rule in self.rules
            if name == service
            for to in rule["to"]
            for p in to["operation"]["ports"]
        }

    def allow(self, caller: str | None, service: str, port: int) -> bool:
        """caller is None for a pod without an identity: only a rule for everybody lets it in."""
        for name, rule in self.rules:
            if name not in (None, service) or str(port) not in [
                p for to in rule["to"] for p in to["operation"]["ports"]
            ]:
                continue
            if "from" not in rule:
                return True
            if caller and any(caller in source["source"].get("serviceAccounts", []) for source in rule["from"]):
                return True
        return False


def probe(namespace: str, name: str, targets: list[tuple[str, int]]) -> list[str]:
    out = kubectl(
        "-n",
        namespace,
        "exec",
        "-i",
        name,
        "--",
        "python",
        "-c",
        PROBE % {"patience": PATIENCE},
        stdin=json.dumps(targets),
    )
    return json.loads(out)


def as_list(items: list[dict]) -> str:
    return json.dumps({"apiVersion": "v1", "kind": "List", "items": items})


@contextmanager
def here(pods: list[dict]) -> Iterator[None]:
    """The pods exist and run inside the block, and are gone after it."""
    kubectl("apply", "-f", "-", stdin=as_list(pods))
    try:
        for p in pods:
            kubectl(
                "-n",
                p["metadata"]["namespace"],
                "wait",
                "pod",
                p["metadata"]["name"],
                "--for=condition=Ready",
                "--timeout=120s",
            )
        yield
    finally:
        kubectl("delete", "-f", "-", "--ignore-not-found", stdin=as_list(pods))


def overhear(nodes: list[str], namespace: str, database: str, inside: str, outside: str) -> list[int]:
    """All machines together: packets, encrypted packets, each marker, SQL reads and writes."""
    words = [inside, outside, "SELECT ", "INSERT INTO"]
    listeners = [
        subprocess.Popen(
            ["kubectl", "-n", OTHER, "exec", f"drill-ear-{i}", "--", "python", "-c", LISTEN, "8", *words],
            stdout=subprocess.PIPE,
            text=True,
        )
        for i in range(len(nodes))
    ]
    for listener in listeners:
        listener.stdout.readline()
    kubectl("-n", namespace, "exec", "drill-recon", "--", "python", "-c", SAY, database, inside)
    kubectl("-n", namespace, "exec", "drill-outsider", "--", "python", "-c", SAY, database, outside, "open")
    counts = [map(int, listener.communicate()[0].split()) for listener in listeners]
    return [sum(column) for column in zip(*counts, strict=True)]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--namespace", default="jwallet")
    namespace = parser.parse_args().namespace
    rules = Rules(namespace)
    if not rules.rules:
        sys.exit(f"namespace {namespace} has no access rules: is it in the mesh?")

    running = json.loads(kubectl("-n", namespace, "get", "pods", "-l", "jwallet.dev/drill!=mesh", "-o", "json"))[
        "items"
    ]
    ready = [
        p
        for p in running
        if any(c["type"] == "Ready" and c["status"] == "True" for c in p["status"].get("conditions", []))
    ]
    services = {p["metadata"]["labels"][NAME]: p for p in ready if NAME in p["metadata"].get("labels", {})}
    image = services["recon"]["spec"]["containers"][0]["image"]
    accounts = sorted(
        {p["spec"]["serviceAccountName"] for p in ready if NAME in p["metadata"].get("labels", {})} - {"default"}
    )
    targets = [
        (service, p["status"]["podIP"], port)
        for service, p in sorted(services.items())
        for port in sorted(
            {c["containerPort"] for k in p["spec"]["containers"] for c in k.get("ports", [])} | rules.ports(service)
        )
        if service != "loadgen"
    ]
    nodes = [n["metadata"]["name"] for n in json.loads(kubectl("get", "nodes", "-o", "json"))["items"]]

    print(f"{len(accounts)} identities and 2 outsiders against {len(targets)} ports of {len(services)} services")
    outsider = pod("drill-outsider", namespace, "default", image, labels={"istio.io/dataplane-mode": "none"})
    callers = [(pod(f"drill-{a}", namespace, a, image), a) for a in accounts]
    callers += [(outsider, None), (pod("drill-namesake", OTHER, "edge-api", image), None)]
    ears = [
        pod(
            f"drill-ear-{i}",
            OTHER,
            "edge-api",
            image,
            hostNetwork=True,
            nodeName=node,
            listens=True,
            labels={"istio.io/dataplane-mode": "none"},
        )
        for i, node in enumerate(nodes)
    ]
    wrong: list[str] = []
    try:
        kubectl(
            "apply",
            "-f",
            "-",
            stdin=as_list(
                [
                    {
                        "apiVersion": "v1",
                        "kind": "Namespace",
                        "metadata": {"name": OTHER, "labels": {"istio.io/dataplane-mode": "ambient"}},
                    },
                    {
                        "apiVersion": "v1",
                        "kind": "ServiceAccount",
                        "metadata": {"name": "edge-api", "namespace": OTHER},
                    },
                ]
            ),
        )

        # 1 and 2. A few at a time: a pod that has talked to every other fills the machine's table of neighbours,
        # which on a standard Linux holds 1,024 for all pods together. Then connections hang.
        def surprises(
            tries: list[tuple[dict, str | None, list[tuple[str, str, int]]]],
        ) -> list[tuple[dict, str | None, list[tuple[str, str, int]]]]:
            """Tries these connections and returns the ones that did not go as the rules say."""
            left = []
            for few in batched(tries, 8, strict=False):
                with here([p for p, _, _ in few]), ThreadPoolExecutor(8) as pool:
                    rows = pool.map(
                        lambda c: probe(
                            c[0]["metadata"]["namespace"], c[0]["metadata"]["name"], [(a, port) for _, a, port in c[2]]
                        ),
                        few,
                    )
                    for (caller, account, wanted), row in zip(few, rows, strict=True):
                        odd = [
                            t
                            for t, got in zip(wanted, row, strict=True)
                            if (got == "open") != rules.allow(account, t[0], t[2])
                        ]
                        if odd:
                            left.append((caller, account, odd))
            return left

        # A hanging connection looks like one that is let through, so what surprises is tried again, later and alone.
        # A real hole is still there then.
        left = surprises([(caller, account, targets) for caller, account in callers])
        for _ in range(2):
            if left:
                sleep(10)
                left = surprises(left)
        for caller, account, odd in left:
            for service, _, port in odd:
                expected = rules.allow(account, service, port)
                wrong.append(
                    f"{caller['metadata']['name']} -> {service}:{port} was {'refused' if expected else 'let in'}, "
                    "the rules say the opposite"
                )
        allowed = sum(rules.allow(account, service, port) for _, account in callers for service, _, port in targets)
        print(
            f"tried {len(callers) * len(targets)} connections: {allowed} should be let in and the others refused; "
            f"{len(wrong)} were not as the rules say"
        )

        # 3.
        inside, outside = "marker-said-inside-the-mesh", "marker-said-in-the-open"
        database = services["cockroach"]["status"]["podIP"]
        speakers = [pod("drill-recon", namespace, "recon", image), outsider]
        with here(ears + speakers):
            heard = overhear(nodes, namespace, database, inside, outside)
        packets, tunnel, from_inside, from_outside, selects, inserts = heard
        print(f"listened to {packets} packets on {len(nodes)} machine(s), {tunnel} of them encrypted between services")
        print(
            f"  marker sent in the open: seen {from_outside} times; marker sent in the mesh: seen {from_inside} times; "
            f"SQL: seen {selects + inserts} times"
        )
        if not from_outside:
            wrong.append("the listener did not hear even the marker sent in the open, so its silence proves nothing")
        if from_inside:
            wrong.append("what is said inside the mesh can be read on the wire")
        if selects + inserts:
            wrong.append("somebody's SQL can be read on the wire")
    finally:
        kubectl("delete", "namespace", OTHER, "--ignore-not-found", "--wait=false")
    for problem in wrong:
        print(f"PROBLEM {problem}")
    print("the mesh holds" if not wrong else f"{len(wrong)} problems")
    return bool(wrong)


if __name__ == "__main__":
    sys.exit(main())
