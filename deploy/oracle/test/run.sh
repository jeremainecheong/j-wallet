#!/usr/bin/env bash
# Rehearses `jw-oracle up` and `destroy` with Oracle's own command line tool against a pretend Oracle: no account, nothing
# created. Needs `oci` (pip install oci-cli), openssl, curl and python3.
set -euo pipefail
[[ $(command -v oci) ]] || { echo "needs oci: pip install oci-cli" >&2; exit 1; }

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="$(mktemp -d)"
port="${PORT:-18087}"
python3 "$here/fake_oracle.py" "$port" 2>"$dir/requests.log" &
fake=$!
trap 'kill $fake 2>/dev/null; rm -rf "$dir"' EXIT

# A sign-in that looks right to the tool: a key, and a token that says when it ends.
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
openssl genrsa -out "$dir/key.pem" 2048 2>/dev/null
printf %s "$(printf '{"alg":"none"}' | b64).$(printf '{"exp":%s}' "$(($(date +%s) + 3600))" | b64).c2ln" >"$dir/token"
cat >"$dir/config" <<EOF
[jwallet]
fingerprint=aa:bb
key_file=$dir/key.pem
tenancy=ocid1.tenancy.oc1..rehearsal
region=ap-singapore-1
security_token_file=$dir/token
EOF
export OCI_CLI_CONFIG_FILE="$dir/config" OCI_CLI_ENDPOINT="http://127.0.0.1:$port" OCI_CLI_SUPPRESS_FILE_PERMISSIONS_WARNING=True
export STATE_DIR="$dir/state" RETRY_SECONDS=0 POLL_SECONDS=0 NO_PROXY=127.0.0.1 no_proxy=127.0.0.1

fail() { echo "FAILED: $*" >&2; tail -n 20 "$dir/requests.log" >&2; exit 1; }
seen() { curl -fsS "$OCI_CLI_ENDPOINT/seen" | python3 -c "import json,sys; seen=json.load(sys.stdin); print($1)"; }

"$here/../bin/jw-oracle" up 2>&1 | tee "$dir/up.log"
[[ "$(cat "$STATE_DIR/ip")" == 192.0.2.10 ]] || fail "the address was not kept"
[[ "$(grep -c 'no free server available yet' "$dir/up.log")" == 2 ]] || fail "it should have asked again twice"
[[ "$(seen 'sorted(r["tcpOptions"]["destinationPortRange"]["min"] for t in seen["things"].values() for r in t.get("ingressSecurityRules", []) if "tcpOptions" in r)')" \
  == "[22, 80, 443]" ]] || fail "ports other than 22, 80 and 443 are open"

"$here/../bin/jw-oracle" up >/dev/null 2>&1
[[ "$(seen 'len(seen["launches"])')" == 1 ]] || fail "a second 'up' asked for a second server"

"$here/../bin/jw-oracle" --trial up >"$dir/trial.log" 2>&1 || { cat "$dir/trial.log"; fail "trial"; }
[[ "$(seen '[(r["displayName"], r["shape"]) for r in seen["launches"]][1:]')" == "[('jwallet-trial', 'VM.Standard.E5.Flex')]" ]] \
  || fail "the trial server should be the second kind asked for"
[[ -s "$STATE_DIR/trial/ip" && "$(seen 'len([i for i in seen["things"] if ".vcn." in i])')" == 1 ]] || fail "the trial server needs no network of its own"
echo jwallet-trial | "$here/../bin/jw-oracle" --trial destroy >/dev/null 2>&1 || fail "destroy the trial server"

echo no | "$here/../bin/jw-oracle" destroy >/dev/null 2>&1 && fail "destroyed without its name"
echo jwallet | "$here/../bin/jw-oracle" destroy >"$dir/destroy.log" 2>&1 || { cat "$dir/destroy.log"; fail "destroy"; }
[[ "$(seen '[t["lifecycleState"] for i, t in seen["things"].items() if "instance" in i]')" == "['TERMINATED', 'TERMINATED']" ]] || fail "the server is still there"
echo "ok"
