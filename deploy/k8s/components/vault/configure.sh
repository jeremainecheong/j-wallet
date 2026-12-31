# Tells Vault who may have which login. Runs inside the Vault pod, on every release and as often as you like:
# scripts/vault.sh sends it there with these set in front.
#   VAULT_TOKEN      the root token the first time, afterwards one of the role "setup"
#   LOGINS           logins.txt without its comments
#   TTL              how long a login lasts
#   NAMESPACE        where the service accounts are
#   KUBERNETES_HOST  whom to ask about their tokens
#   DATABASE_URL     with {{username}} and {{password}}
#   ADMIN_PASSWORD   only when Vault cannot get into the database (any more)
set -eu
export VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN
quiet() { "$@" >/dev/null; }
has() { vault "$1" list -format=json | grep -q "\"$2/\""; }

has audit stdout || quiet vault audit enable -path=stdout file file_path=stdout
has auth kubernetes || quiet vault auth enable kubernetes
has secrets database || quiet vault secrets enable database
quiet vault write auth/kubernetes/config kubernetes_host="${KUBERNETES_HOST}"

# For the next run of this script.
quiet vault policy write setup - <<'POLICY'
path "sys/policies/acl/*" { capabilities = ["create", "read", "update", "delete", "list"] }
path "sys/audit"          { capabilities = ["read", "sudo"] }
path "sys/audit/*"        { capabilities = ["create", "read", "update", "delete", "sudo"] }
path "sys/auth"           { capabilities = ["read"] }
path "sys/auth/*"         { capabilities = ["create", "read", "update", "sudo"] }
path "sys/mounts"         { capabilities = ["read"] }
path "sys/mounts/*"       { capabilities = ["create", "read", "update"] }
path "sys/leases/*"       { capabilities = ["create", "read", "update", "list", "sudo"] }
path "auth/kubernetes/*"  { capabilities = ["create", "read", "update", "delete", "list"] }
path "database/*"         { capabilities = ["create", "read", "update", "delete", "list"] }
POLICY
quiet vault write auth/kubernetes/role/setup audience=vault token_policies=setup token_ttl=10m \
  bound_service_account_names=vault-setup bound_service_account_namespaces="${NAMESPACE}"

if [ -n "${ADMIN_PASSWORD:-}" ]; then
  # Vault then changes the password at once, so that nobody but Vault knows it.
  quiet vault write database/config/jwallet plugin_name=postgresql-database-plugin allowed_roles='*' \
    connection_url="${DATABASE_URL}" password_authentication=scram-sha-256 username=vault_admin password="${ADMIN_PASSWORD}" \
    username_template='{{.RoleName}}-{{unix_time}}-{{random 6 | lowercase}}'
  quiet vault write -force database/rotate-root/jwallet
fi

# A login ends with its connections, not only for new ones: they work as the role, and would outlive the user. First
# nobody new gets in, then twice, for one that was just being made, and all before the user is gone, because CockroachDB
# cannot do it afterwards. The Vault token it hangs on lasts a little longer.
cancel='CANCEL SESSIONS IF EXISTS (WITH s AS (SHOW CLUSTER SESSIONS) SELECT session_id FROM s WHERE user_name = '"'{{name}}'"');'
end="ALTER USER IF EXISTS \"{{name}}\" NOLOGIN; ${cancel} ${cancel} DROP USER IF EXISTS \"{{name}}\";"
login() { # Vault role, database role or nothing, seconds
  make="CREATE USER \"{{name}}\" PASSWORD '{{password}}' VALID UNTIL '{{expiration}}';"
  [ -z "$2" ] || make="${make} GRANT $2 TO \"{{name}}\";"
  # The database makes users outside of transactions, so one whose second half failed must be taken away again.
  quiet vault write "database/roles/$1" db_name=jwallet default_ttl="$3" max_ttl="$3" \
    creation_statements="${make}" revocation_statements="${end}" rollback_statements="${end}"
}
printf '%s\n' "${LOGINS}" | while read -r service role; do
  login "${service}" "${role}" "${TTL}"
  printf 'path "database/creds/%s" { capabilities = ["read"] }\n' "${service}" | quiet vault policy write "${service}" -
  quiet vault write "auth/kubernetes/role/${service}" audience=vault token_policies="${service}" token_ttl="$((TTL + 300))" \
    bound_service_account_names="${service}" bound_service_account_namespaces="${NAMESPACE}"
done

# Can Vault really make one? The host decides what to do when not.
login probe "" 60
lease="$(vault read -field=lease_id database/creds/probe 2>/dev/null)" || { echo "no way in"; exit 0; }
quiet vault lease revoke -sync "${lease}"
echo "ready"
