#!/usr/bin/env bash
# Creates or updates one Secret per service, each holding only what that
# service needs:
#   jwallet-stripe        STRIPE_* and RECON_STRIPE_KEY (stripe-bridge roles, recon)
#   jwallet-core          JWALLET_FIELD_KEYS, WEBHOOK_SECRET_KEYS, MAIL_SECRETS_KEY and every CORE_TOKEN_* it accepts
#   jwallet-ledger-log    LEDGER_LOG_KEY, which signs the log of sealed journals (core-ledger-log)
#   jwallet-clickhouse    CLICKHOUSE_PASSWORD (clickhouse, core, core-reports-feed)
#   jwallet-lake          LAKE_SECRET_KEY (lake, lake-storage)
#   jwallet-webhooks      WEBHOOK_SECRET_KEYS (webhook-delivery)
#   jwallet-mail          MAIL_SECRETS_KEY, RESEND_API_KEY, SMTP_URL (mail roles)
#   jwallet-edge-api      SECRET_KEY_BASE, OPS_API_TOKEN, CORE_TOKEN_EDGE_API
#   jwallet-orchestrator  CORE_TOKEN_ORCHESTRATOR
#   jwallet-web           OPS_API_TOKEN
#   grafana-admin         GRAFANA_ADMIN_PASSWORD (components/observability)
#   cockroach-certs       certificates of the database, for its pod only (components/vault); replaced 90 days before they end
#   cockroach-ca          the key that signs them, which no pod gets
#   jwallet-loadgen       CORE_TOKEN_LOADGEN, only with LOADGEN=1 (test stacks)
# Values come from an env file (Stripe sandbox keys only). What it leaves out
# is kept from the cluster's existing Secrets, or generated the first time.
# Usage: [LOADGEN=1] secrets.sh [ENV_FILE]   (default: .env, else .env.example)
source "$(dirname "$0")/lib.sh"
env_file="${1:-}"
if [[ -z "${env_file}" ]]; then
  env_file="${REPO_ROOT}/.env"
  [[ -f "${env_file}" ]] || env_file="${REPO_ROOT}/.env.example"
fi
if grep -q '^STRIPE_SECRET_KEY=sk_live' "${env_file}"; then
  echo "refusing live Stripe keys: sandbox (sk_test_) only" >&2
  exit 1
fi
ensure_namespace
# Secrets pass through files only this user can read, removed however we exit.
umask 077
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

in_cluster() { kc get secret "$1" -o jsonpath="{.data.$2}" 2>/dev/null | base64 -d || true; }

# value KEY SECRET GENERATED: KEY from the env file, else from SECRET in the
# cluster, else from the jwallet-stripe Secret that used to hold everything,
# else GENERATED. The local values in .env.example are public, so they never count.
value() {
  local key="$1" found
  found="$(sed -n "s/^${key}=//p" "${env_file}" | grep -vE '^(replace_me.*|local[:-].*)?$' | tail -n 1 || true)"
  [[ -n "${found}" ]] || found="$(in_cluster "$2" "${key}")"
  [[ -n "${found}" ]] || found="$(in_cluster jwallet-stripe "${key}")"
  echo "${found:-$3}"
}
# put SECRET KEY VALUE
put() { echo "$2=$3" >> "${tmp}/$1"; }
random() { openssl rand -hex 32; }

grep -E '^(STRIPE_[A-Z_]+|RECON_STRIPE_KEY)=' "${env_file}" > "${tmp}/jwallet-stripe" || true

ops_token="$(value OPS_API_TOKEN jwallet-edge-api "$(random)")"
edge_token="$(value CORE_TOKEN_EDGE_API jwallet-core "$(random)")"
orchestrator_token="$(value CORE_TOKEN_ORCHESTRATOR jwallet-core "$(random)")"

put jwallet-core JWALLET_FIELD_KEYS "$(value JWALLET_FIELD_KEYS jwallet-core "k1:$(random)")"
put jwallet-core CORE_TOKEN_EDGE_API "${edge_token}"
put jwallet-core CORE_TOKEN_ORCHESTRATOR "${orchestrator_token}"
put jwallet-ledger-log LEDGER_LOG_KEY "$(value LEDGER_LOG_KEY jwallet-ledger-log "$(random)")"
put jwallet-clickhouse CLICKHOUSE_PASSWORD "$(value CLICKHOUSE_PASSWORD jwallet-clickhouse "$(random)")"
put jwallet-lake LAKE_SECRET_KEY "$(value LAKE_SECRET_KEY jwallet-lake "$(random)")"
webhook_keys="$(value WEBHOOK_SECRET_KEYS jwallet-core "k1:$(random)")"
put jwallet-core WEBHOOK_SECRET_KEYS "${webhook_keys}"
put jwallet-webhooks WEBHOOK_SECRET_KEYS "${webhook_keys}"
mail_key="$(value MAIL_SECRETS_KEY jwallet-core "$(random)")"
put jwallet-core MAIL_SECRETS_KEY "${mail_key}"
put jwallet-mail MAIL_SECRETS_KEY "${mail_key}"
put jwallet-mail RESEND_API_KEY "$(value RESEND_API_KEY jwallet-mail "")"
put jwallet-mail SMTP_URL "$(value SMTP_URL jwallet-mail "")"
put jwallet-edge-api SECRET_KEY_BASE "$(value SECRET_KEY_BASE jwallet-edge-api "$(random)")"
put jwallet-edge-api OPS_API_TOKEN "${ops_token}"
put jwallet-edge-api CORE_TOKEN_EDGE_API "${edge_token}"
put jwallet-orchestrator CORE_TOKEN_ORCHESTRATOR "${orchestrator_token}"
put jwallet-web OPS_API_TOKEN "${ops_token}"
put grafana-admin GRAFANA_ADMIN_PASSWORD "$(value GRAFANA_ADMIN_PASSWORD grafana-admin "$(random)")"
if [[ "${LOADGEN:-}" == 1 ]]; then
  loadgen_token="$(value CORE_TOKEN_LOADGEN jwallet-core "$(random)")"
  put jwallet-core CORE_TOKEN_LOADGEN "${loadgen_token}"
  put jwallet-loadgen CORE_TOKEN_LOADGEN "${loadgen_token}"
fi

# jwallet-stripe goes last: until then it may still hold the only copy of the
# keys being moved out of it.
for name in jwallet-core jwallet-ledger-log jwallet-clickhouse jwallet-lake jwallet-webhooks jwallet-mail jwallet-edge-api jwallet-orchestrator jwallet-web grafana-admin jwallet-loadgen jwallet-stripe; do
  [[ -f "${tmp}/${name}" ]] || continue
  kc create secret generic "${name}" --from-env-file="${tmp}/${name}" --dry-run=client -o yaml | kc apply -f -
done

certs="${tmp}/certs"
mkdir "${certs}"
for file in ca.crt node.crt node.key client.root.crt client.root.key; do in_cluster cockroach-certs "${file//./\\.}" > "${certs}/${file}"; done
in_cluster cockroach-ca 'ca\.key' > "${certs}/ca.key"
"${K8S_DIR}/scripts/db-certs.sh" "${certs}"
from_files() { kc create secret generic "$1" "${@:2}" --dry-run=client -o yaml | kc apply -f -; }
from_files cockroach-ca --from-file="${certs}/ca.key"
rm "${certs}/ca.key"
from_files cockroach-certs --from-file="${certs}"

echo "secrets set, Stripe keys from ${env_file}"
