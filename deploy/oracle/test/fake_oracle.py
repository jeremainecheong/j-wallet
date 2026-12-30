"""Just enough of Oracle Cloud's API for jw-oracle, so test/run.sh can rehearse it with no account.

It runs out of servers for the first FULL_FOR launches, and refuses anything beyond the Always Free allowance.
"""

import base64
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

VERSION = "/20160918/"
full_for = int(os.environ.get("FULL_FOR", "2"))
things: dict[str, dict] = {}
launches: list[dict] = []


def add(kind, **fields):
    thing = {"id": f"ocid1.{kind}.{len(things) + 1}", "timeCreated": "2026-12-30T00:00:00Z", **fields}
    things[thing["id"]] = thing
    return thing


class Refused(Exception):
    pass


def launch(body):
    global full_for
    source, shape = body["sourceDetails"], body["shapeConfig"]
    if body["displayName"] == "jwallet-trial":
        if body["shape"] == "VM.Standard.E4.Flex":
            raise Refused(400, "LimitExceeded", "not in this trial")
        assert shape["ocpus"] == 2 and shape["memoryInGBs"] == 16
    elif body["shape"] != "VM.Standard.A1.Flex" or shape["ocpus"] > 2 or shape["memoryInGBs"] > 12:
        raise Refused(400, "LimitExceeded", "more than the free cores or memory")
    if source["bootVolumeSizeInGBs"] > 200:
        raise Refused(400, "LimitExceeded", "more than the free disk")
    if full_for > 0 and body["displayName"] == "jwallet":
        full_for -= 1
        raise Refused(500, "InternalError", "Out of host capacity.")
    launches.append(body)
    assert body["metadata"]["ssh_authorized_keys"].startswith("ssh-ed25519 ")
    assert base64.b64decode(body["metadata"]["user_data"]).startswith(b"#!/bin/bash")
    assert body["createVnicDetails"]["assignPublicIp"] is True
    assert body["createVnicDetails"]["subnetId"] in things
    return add("instance", displayName=body["displayName"], lifecycleState="RUNNING", shape=body["shape"], region="ap-singapore-1",
               availabilityDomain=body["availabilityDomain"], compartmentId=body["compartmentId"])


def answer(method, path, query, body):
    kind, _, rest = path.partition("/")
    if kind == "tenancies":
        return [{"regionName": "us-ashburn-1", "regionKey": "IAD", "status": "READY", "isHomeRegion": False},
                {"regionName": "ap-singapore-1", "regionKey": "SIN", "status": "READY", "isHomeRegion": True}]
    if kind == "availabilityDomains":
        return [{"name": "abcd:AP-SINGAPORE-1-AD-1", "id": "ad1", "compartmentId": "t"}]
    if kind == "images":
        assert query["operatingSystem"] == ["Canonical Ubuntu"] and query["shape"][0].startswith("VM.Standard")
        return [{"id": "ocid1.image.1", "displayName": "Canonical-Ubuntu-24.04-aarch64", "timeCreated": "2026-12-01T00:00:00Z"}]
    if kind == "vnicAttachments":
        return [{"id": "va1", "vnicId": "vnic1", "lifecycleState": "ATTACHED"}]
    if kind == "vnics":
        return {"id": "vnic1", "publicIp": "192.0.2.10", "lifecycleState": "AVAILABLE"}
    if rest:
        if rest not in things:
            raise Refused(404, "NotAuthorizedOrNotFound", rest)
        if method == "PUT":
            things[rest].update(body)
        if method == "DELETE":
            things[rest]["lifecycleState"] = "TERMINATED"
            return None
        return things[rest]
    singular = kind.rstrip("s")
    if method == "GET":
        name = query.get("displayName")
        return [t for t in things.values() if t["id"].startswith(f"ocid1.{singular}.") and (not name or t.get("displayName") in name)]
    if kind == "instances":
        return launch(body)
    if kind == "vcns":
        body = {**body, "defaultRouteTableId": add("routeTable")["id"], "defaultSecurityListId": add("securityList")["id"]}
    return add(singular, **body, lifecycleState="AVAILABLE")


class Handler(BaseHTTPRequestHandler):
    def handle_one(self):
        url = urlparse(self.path)
        length = int(self.headers.get("content-length") or 0)
        body = json.loads(self.rfile.read(length)) if length else {}
        if url.path == "/seen":
            return self.reply(200, {"launches": launches, "things": things})
        try:
            self.reply(200, answer(self.command, url.path.removeprefix(VERSION).rstrip("/"), parse_qs(url.query), body))
        except Refused as refused:
            status, code, message = refused.args
            self.reply(status, {"code": code, "message": message})

    do_GET = do_POST = do_PUT = do_DELETE = handle_one

    def reply(self, status, value):
        data = b"" if value is None else json.dumps(value).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("opc-request-id", "rehearsal")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        print(self.command, self.path, args[1], file=sys.stderr)


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
