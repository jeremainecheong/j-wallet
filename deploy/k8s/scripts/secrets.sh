#!/usr/bin/env bash
# Creates or updates the jwallet-stripe Secret: the STRIPE_* and RECON_STRIPE_KEY
# values from an env file (Stripe sandbox keys only), plus edge-api's Rails
# SECRET_KEY_BASE (taken from the file, else kept from the existing Secret, else
# generated). Usage: secrets.sh [ENV_FILE]   (default: .env, else .env.example)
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
tmp="${TMPDIR:-/tmp}/jwallet-stripe.env"
grep -E '^(STRIPE_[A-Z_]+|RECON_STRIPE_KEY|SECRET_KEY_BASE)=' "${env_file}" > "${tmp}" || true
if ! grep -q '^SECRET_KEY_BASE=.' "${tmp}"; then
  existing=$(kc get secret jwallet-stripe -o jsonpath='{.data.SECRET_KEY_BASE}' 2>/dev/null | base64 -d || true)
  echo "SECRET_KEY_BASE=${existing:-$(openssl rand -hex 64)}" >> "${tmp}"
fi
kc create secret generic jwallet-stripe --from-env-file="${tmp}" --dry-run=client -o yaml | kc apply -f -
rm -f "${tmp}"
echo "jwallet-stripe secret set from ${env_file}"
