#!/usr/bin/env bash
# Creates or updates the jwallet-stripe Secret: the STRIPE_* and RECON_STRIPE_KEY
# values from an env file (Stripe sandbox keys only), plus edge-api's Rails
# SECRET_KEY_BASE, the ops console's OPS_API_TOKEN, core's field encryption
# keys, JWALLET_FIELD_KEYS, and the mail keys (taken from the file, else kept from the existing
# Secret, else generated).
# Usage: secrets.sh [ENV_FILE]   (default: .env, else .env.example)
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
"${KUBECTL[@]}" create namespace "${NAMESPACE}" --dry-run=client -o yaml | "${KUBECTL[@]}" apply -f - >/dev/null
# Keys pass through a file only this user can read, removed however we exit.
umask 077
tmp="$(mktemp)"
trap 'rm -f "${tmp}"' EXIT
grep -E '^(STRIPE_[A-Z_]+|RECON_STRIPE_KEY|SECRET_KEY_BASE|OPS_API_TOKEN|JWALLET_FIELD_KEYS|MAIL_SECRETS_KEY|RESEND_API_KEY|SMTP_URL)=' "${env_file}" > "${tmp}" || true

# Keeps KEY from the env file when it is set to a real value, else from the
# existing Secret, else adds NEW_VALUE. The local: field key in .env.example
# is public, so it never counts as real.
fill() {
  local key="$1" new_value="$2" existing
  sed -i -E "/^${key}=(replace_me.*|local:.*)?$/d" "${tmp}"
  grep -q "^${key}=" "${tmp}" && return
  existing=$(kc get secret jwallet-stripe -o jsonpath="{.data.${key}}" 2>/dev/null | base64 -d || true)
  echo "${key}=${existing:-${new_value}}" >> "${tmp}"
}
fill SECRET_KEY_BASE "$(openssl rand -hex 32)"
fill OPS_API_TOKEN "$(openssl rand -hex 32)"
fill MAIL_SECRETS_KEY "$(openssl rand -hex 32)"
fill JWALLET_FIELD_KEYS "k1:$(openssl rand -hex 32)"
kc create secret generic jwallet-stripe --from-env-file="${tmp}" --dry-run=client -o yaml | kc apply -f -
echo "jwallet-stripe secret set from ${env_file}"
