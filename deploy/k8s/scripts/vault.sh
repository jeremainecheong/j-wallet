#!/usr/bin/env bash
# Vault, which gives every service a database login that lasts an hour (components/vault).
#
#   vault.sh setup        starts Vault the first time and tells it who may have which login. Safe to run any number
#                         of times; up.sh and release.sh do. Also repairs it: when Vault's volume was lost, or the
#                         database was restored from a backup, it begins anew.
#   vault.sh login        a login for a person, which reads what the ops console reads, for an hour
#   vault.sh cut SERVICE  ends every login of a service now; its pods get new ones by themselves
#   vault.sh doors open   lets our services into the database without a password: while a running cluster moves to
#                         this, or back to a release from before it
#   vault.sh doors shut
#
#   VAULT_LOGIN_SECONDS   how long a login lasts (3600)
source "$(dirname "$0")/lib.sh"
# test/vault/drill.sh runs all this without Kubernetes and puts its own commands here.
VAULT_EXEC="${VAULT_EXEC:-${KUBECTL[*]} -n ${NAMESPACE} exec -i vault-0 -c vault --}"
flags="$([[ -n "${COCKROACH_EXEC:-}" ]] || database_flags)"
COCKROACH_EXEC="${COCKROACH_EXEC:-${KUBECTL[*]} -n ${NAMESPACE} exec -i cockroach-0 -c cockroach --}"
DATABASE="postgresql://{{username}}:{{password}}@${VAULT_DATABASE_HOST:-cockroach}:26257/jwallet?sslmode=disable"
# shellcheck disable=SC2153 # from lib.sh
logins="$(sed -E '/^#|^$/d; s/ +/ /' "${K8S_DIR}/components/vault/logins.txt")"

# Command prefixes, split on purpose.
# shellcheck disable=SC2086
in_vault() { ${VAULT_EXEC} "$@"; }
# shellcheck disable=SC2086
sql() { ${COCKROACH_EXEC} ./cockroach sql ${flags} --format=tsv "$@"; }
address='export VAULT_ADDR=http://127.0.0.1:8200'
pod_token() { if [[ -n "${POD_TOKEN:-}" ]]; then ${POD_TOKEN} "$1"; else kc create token "$1" --audience=vault --duration=10m; fi; }
field() { python3 -c 'import json,sys; print(json.load(sys.stdin)'"$1"')'; }
# Secrets go to the pod on standard input, where nobody can read them in a list of processes.
token_as() { # service account, Vault role
  # shellcheck disable=SC2016 # for the shell in the pod
  printf '%s\njwt=$(cat <<"T"\n%s\nT\n)\nvault write -field=token auth/kubernetes/login role=%s jwt="${jwt}"\n' \
    "${address}" "$(pod_token "$1")" "$2" | in_vault sh
}

keep() { # KEY=VALUE...  the Secret vault-unseal
  if [[ -n "${KEYS_DIR:-}" ]]; then for pair in "$@"; do (umask 077; printf '%s' "${pair#*=}" >"${KEYS_DIR}/${pair%%=*}"); done; return; fi
  local file; file="$(mktemp)"; printf '%s\n' "$@" >"${file}"
  kc create secret generic vault-unseal --from-env-file="${file}" --dry-run=client -o yaml | kc apply -f - >/dev/null
  rm -f "${file}"
}
kept() { # KEY
  if [[ -n "${KEYS_DIR:-}" ]]; then cat "${KEYS_DIR}/$1" 2>/dev/null || true; return; fi
  kc get secret vault-unseal -o jsonpath="{.data.$1}" 2>/dev/null | base64 -d || true
}

wait_for_vault() { # prints "true" when Vault has been started before
  local status
  for _ in $(seq 120); do
    # 2 means sealed, which is an answer too.
    status="$(in_vault sh -c "${address}; vault status -format=json" 2>/dev/null || true)"
    if [[ -n "${status}" ]]; then field '["initialized"]' <<<"${status}"; return; fi
    sleep 1
  done
  echo "Vault does not answer" >&2
  return 1
}
unseal() {
  for _ in $(seq 60); do
    printf '%s\nvault operator unseal "%s" >/dev/null; vault status >/dev/null\n' "${address}" "$(kept key)" | in_vault sh 2>/dev/null && return
    sleep 1
  done
  echo "Vault stays sealed: is the Secret vault-unseal the one it was started with?" >&2
  return 1
}
configure() { # token, password of vault_admin or nothing
  {
    printf 'VAULT_TOKEN=%s ADMIN_PASSWORD=%s TTL=%s NAMESPACE=%s KUBERNETES_HOST=%s\n' "$1" "$2" \
      "${VAULT_LOGIN_SECONDS:-3600}" "${NAMESPACE}" "${KUBERNETES_HOST:-https://kubernetes.default.svc}"
    printf "DATABASE_URL='%s'\nLOGINS='%s'\n" "${DATABASE}" "${logins}"
    cat "${K8S_DIR}/components/vault/configure.sh"
  } | in_vault sh
}

setup() {
  local token started password said
  started="$(wait_for_vault)"
  if [[ "${started,,}" != true ]]; then
    local made
    made="$(in_vault sh -c "${address}; vault operator init -key-shares=1 -key-threshold=1 -format=json")"
    keep "key=$(field '["unseal_keys_b64"][0]' <<<"${made}")" "first_token=$(field '["root_token"]' <<<"${made}")"
  fi
  unseal
  # The all-powerful first token is needed once, and kept only until that is done.
  token="$(kept first_token)"
  [[ -n "${token}" ]] || token="$(token_as vault-setup setup)"

  sql >/dev/null <<'SQL'
CREATE USER IF NOT EXISTS vault_admin;
ALTER USER vault_admin WITH CREATEROLE CREATELOGIN;
GRANT SYSTEM CANCELQUERY, VIEWACTIVITY TO vault_admin;
-- Giving a new user its role would otherwise wait for every open transaction.
ALTER ROLE ALL SET allow_role_memberships_to_change_during_transaction = true;
-- For the database's profile (jwallet_monitor/database_profile.py). It shows statements without their values.
GRANT SYSTEM VIEWDEBUG TO monitor;
CREATE ROLE IF NOT EXISTS person;
GRANT ops_reader TO person;
GRANT SYSTEM VIEWACTIVITY, VIEWCLUSTERMETADATA TO person;
SQL
  said="$(configure "${token}" "")"
  if [[ "${said}" != *ready ]]; then
    password="$(openssl rand -hex 24)"
    sql >/dev/null <<<"ALTER USER vault_admin WITH PASSWORD '${password}';"
    said="$(configure "${token}" "${password}")"
    [[ "${said}" == *ready ]] || { echo "Vault cannot make logins: ${said}" >&2; return 1; }
  fi
  if [[ -n "$(kept first_token)" ]]; then
    printf '%s VAULT_TOKEN=%s\nvault token revoke -self >/dev/null\n' "${address}" "${token}" | in_vault sh
    keep "key=$(kept key)" "first_token="
  fi
  leftovers
  echo "Vault gives out database logins"
}

# Users made by a Vault that no longer exists, or that came back with a backup. Theirs ran out, so nobody can be using them.
leftovers() {
  local user long=$((2 * ${VAULT_LOGIN_SECONDS:-3600}))
  # Whoever makes logins short for a while must not end the long ones of before.
  ((long >= 7200)) || long=7200
  sql -e "SELECT username FROM [SHOW USERS] WHERE username ~ '^[a-z-]+-[0-9]{10}-[a-z0-9]{6}\$'
          AND substring(username, '-([0-9]{10})-')::INT < extract(epoch FROM now()) - ${long}" </dev/null 2>/dev/null | tail -n +2 |
    while read -r user; do sql -e "DROP USER IF EXISTS \"${user}\"" </dev/null >/dev/null; done
}

login() {
  local made
  made="$(printf '%s VAULT_TOKEN=%s\nvault read -format=json database/creds/person\n' "${address}" "$(token_as person person)" | in_vault sh)"
  echo "postgresql://$(field '["data"]["username"]' <<<"${made}"):$(field '["data"]["password"]' <<<"${made}")@localhost:26257/jwallet?sslmode=disable"
  cat >&2 <<TEXT
Good for $(($(field '["lease_duration"]' <<<"${made}") / 60)) minutes, here and for the console on https://localhost:8080. To reach both, except on kind:
  kubectl -n ${NAMESPACE} port-forward svc/cockroach 26257 8080
TEXT
}

cut_off() {
  grep -q "^$1 " <<<"${logins}" || { echo "no logins for ${1:-nobody}: see components/vault/logins.txt" >&2; return 1; }
  # Again when one of them could not be ended, for example because it was running out at that moment.
  printf '%s VAULT_TOKEN=%s\nfor try in 1 2 3 4 5; do vault lease revoke -sync -prefix database/creds/%s && exit; sleep 1; done; exit 1\n' \
    "${address}" "$(token_as vault-setup setup)" "$1" | in_vault sh
}

doors() {
  case "${1:-}" in
    open)
      sql >/dev/null -e "SET CLUSTER SETTING server.host_based_authentication.configuration =
        e'host all $(cut -d' ' -f2 <<<"${logins}" | grep -v '^person$' | sort -u | paste -sd,) all trust\nhost all all all password';" </dev/null
      ;;
    shut) sql >/dev/null -e "RESET CLUSTER SETTING server.host_based_authentication.configuration;" </dev/null ;;
    *) echo "doors open or doors shut?" >&2; return 1 ;;
  esac
}

case "${1:-}" in
  setup) setup ;;
  login) login ;;
  cut) cut_off "${2:-}" ;;
  doors) doors "${2:-}" ;;
  *) sed -n '2,/^source/p' "$0" | sed -e '/^source/d' -e 's/^# \{0,1\}//'; exit 1 ;;
esac
