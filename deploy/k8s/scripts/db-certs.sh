#!/usr/bin/env bash
# The certificates of CockroachDB: one for its servers, and one that makes scripts inside its pod root.
# Usage: db-certs.sh DIR   keeps what is in DIR and still good for 90 days, and makes the rest. Needs openssl.
set -euo pipefail
cd "${1:?usage: db-certs.sh DIR}"
umask 077
good() { [[ -s "$1" ]] && openssl x509 -checkend 7776000 -noout -in "$1" >/dev/null; }
signed() { # name on the certificate, file, its uses and names
  openssl req -newkey rsa:2048 -nodes -subj "/O=Cockroach/CN=$1" -keyout "$2.key" -out request 2>/dev/null
  openssl x509 -req -in request -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 -out "$2.crt" -extfile <(printf '%s\n' "${@:3}") 2>/dev/null
}

if ! good ca.crt || [[ ! -s ca.key ]]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/O=Cockroach/CN=Cockroach CA" -keyout ca.key -out ca.crt 2>/dev/null
  rm -f node.* client.root.*
fi
# Every name somebody calls the database by, and the servers each other (components/copies).
good node.crt || signed node node "extendedKeyUsage=serverAuth,clientAuth" \
  "subjectAltName=IP:127.0.0.1,DNS:localhost,DNS:cockroach,DNS:cockroach.jwallet,DNS:cockroach.jwallet.svc,DNS:cockroach.jwallet.svc.cluster.local,DNS:*.cockroach,DNS:*.cockroach-nodes"
good client.root.crt || signed root client.root "extendedKeyUsage=clientAuth"
rm -f request ca.srl
