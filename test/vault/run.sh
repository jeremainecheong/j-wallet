#!/usr/bin/env bash
# Services at work while their database logins are replaced, taken away and while Vault is gone: a real Vault and a
# real CockroachDB, set up by the scripts that Kubernetes uses. Logins last 12 seconds here instead of an hour.
# About two minutes.
#
#   test/vault/run.sh            up, drill, down (make login-drill)
#   test/vault/run.sh up | drill | down
#
# Needs Docker, uv, and the gems of ruby/core. RUBY is the command that starts ruby, if yours runs elsewhere.
set -euo pipefail
cd "$(dirname "$0")/../.."
image() { sed -n "s#^ *image: *\($1:[^ ]*\).*#\1#p" "$2" | head -1; }
export WORK="${WORK:-/tmp/jwallet-login-drill}" KEY=drill NO_PROXY="*"
database=jwallet-login-db vault=jwallet-login-vault net=jwallet-login
export VAULT_LOGIN_SECONDS="${VAULT_LOGIN_SECONDS:-12}" VAULT_DATABASE_HOST="${database}" KEYS_DIR="${WORK}/vault/unseal" KUBERNETES_HOST=http://kubernetes:8090
export VAULT_EXEC="docker exec -i ${vault}" COCKROACH_EXEC="docker exec -i ${database}"
export POD_TOKEN="python3 test/vault/kubernetes.py token"

start_vault() {
  docker run -d --name "${vault}" --network "${net}" -p 8290:8200 --user "$(id -u):0" -e VAULT_ADDR=http://127.0.0.1:8200 -e HOME=/tmp \
    -v "${WORK}/vault:/vault" -v "${WORK}/pod:/var/run/secrets/kubernetes.io/serviceaccount:ro" --entrypoint /bin/sh "$(image hashicorp/vault deploy/k8s/components/vault/vault.yaml)" -c "$(cat "${WORK}/start")" >/dev/null
}

up() {
  down 2>/dev/null
  mkdir -p "${WORK}"/{certs,pod,vault/server,vault/data,vault/unseal}
  # Vault is started as in the cluster: its settings and its command come from vault.yaml.
  uv run --quiet --with pyyaml python - <<'PY'
import os, pathlib, yaml
work = pathlib.Path(os.environ["WORK"])
docs = {d["kind"]: d for d in yaml.safe_load_all(open("deploy/k8s/components/vault/vault.yaml"))}
(work / "vault/server/vault.hcl").write_text(docs["ConfigMap"]["data"]["vault.hcl"])
(work / "start").write_text(docs["StatefulSet"]["spec"]["template"]["spec"]["containers"][0]["command"][2])
PY
  deploy/k8s/scripts/db-certs.sh "${WORK}/certs"
  cp "${WORK}/certs/ca.crt" "${WORK}/pod/ca.crt"; echo drill >"${WORK}/pod/token"
  docker network create "${net}" >/dev/null
  docker run -d --name jwallet-login-kubernetes --network "${net}" --network-alias kubernetes -e KEY -v "${PWD}/test/vault:/drill:ro" \
    "ruby:$(cat .ruby-version)" python3 /drill/kubernetes.py serve 8090 >/dev/null
  docker run -d --name "${database}" --network "${net}" -p 26457:26257 -v "${WORK}/certs:/cockroach/certs:ro" -e COCKROACH_CERTS_DIR=/cockroach/certs \
    --entrypoint ./cockroach "$(image cockroachdb/cockroach deploy/k8s/base/infra/cockroach.yaml)" \
    start-single-node --certs-dir=/cockroach/certs --accept-sql-without-tls --advertise-addr=localhost --store=type=mem,size=2GiB >/dev/null
  start_vault
  until docker exec "${database}" ./cockroach sql -e "SELECT 1" >/dev/null 2>&1; do sleep 0.5; done
  # The roles that the migrations make, and one table instead of two hundred.
  { sed -E '/^#|^$/d; /^person/d; s/^[^ ]+ +(.*)/CREATE USER IF NOT EXISTS \1;/' deploy/k8s/components/vault/logins.txt
    echo "CREATE DATABASE jwallet; CREATE TABLE jwallet.public.drill (id INT PRIMARY KEY, amount INT NOT NULL);
          INSERT INTO jwallet.public.drill SELECT i, 100 FROM generate_series(1, 200) AS g(i);
          GRANT SELECT, UPDATE ON jwallet.public.drill TO ruby_core, python_recon; GRANT CHANGEFEED ON jwallet.public.drill TO ruby_core;
          SET CLUSTER SETTING kv.rangefeed.enabled = true;"; } | docker exec -i "${database}" ./cockroach sql >/dev/null 2>&1
  deploy/k8s/scripts/vault.sh setup
}

down() {
  docker rm -f "${database}" "${vault}" jwallet-login-kubernetes >/dev/null 2>&1 || true
  docker network rm "${net}" >/dev/null 2>&1 || true
  rm -rf "${WORK}"
}

case "${1:-all}" in
  up) up ;;
  drill) shift; python3 test/vault/drill.py "$@" ;;
  vault) mkdir -p "${WORK}/vault/data"; start_vault; deploy/k8s/scripts/vault.sh setup ;; # for drill.py
  down) down ;;
  all) trap down EXIT; up; python3 test/vault/drill.py ;;
  *) sed -n '2,/^set/p' "$0" | sed -e '/^set/d' -e 's/^# \{0,1\}//'; exit 2 ;;
esac
