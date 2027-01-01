# 0039. Expiring database credentials

Status: accepted (2027-01-01). For Kubernetes; Docker Compose, and the live demo that runs on it, are unchanged.

## Context

The mesh decides which services reach the database ([ADR 0030](0030-services-prove-who-they-are.md)). The database itself had no
authentication: CockroachDB ran in insecure mode, where a user name is enough and there are no passwords. An attacker who got past
the mesh, or into one pod with database access, could connect as root and control the ledger.

The usual answer is a password for each service, in a Secret. Such a password never expires. It is the same in every replica of a
service, ends up in backups, shells and logs, and is rarely rotated, because rotation requires a coordinated restart.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/logins-dark.svg"><img src="../images/logins-light.svg" width="100%" alt="Short-lived database credentials on Kubernetes. 1: Kubernetes gives each pod a token that proves its service. 2: the pod logs in to Vault with it. 3: Vault verifies the token with Kubernetes. 4: Vault creates a CockroachDB user for this pod alone, with the rights of the service's role, and returns the password. 5: the pod connects with it. After half an hour the pod gets a new user without interrupting payments, and after an hour CockroachDB drops the first one. Expired or guessed passwords are refused."></picture>

**The database authenticates every client.** CockroachDB runs in secure mode with certificates. Only scripts inside its own pod
can connect as root.

**No permanent passwords.** [Vault](https://developer.hashicorp.com/vault) creates a user for each pod when it starts, such as
`core-1798749277-abc123`, with a password that lasts an hour. The pod authenticates with its Kubernetes service account token,
which Vault verifies with Kubernetes. The new user is a member of the service's existing database role, and
[`logins.txt`](../../deploy/k8s/components/vault/logins.txt) is the complete list. Two replicas of core are two users, so the
database's own log shows which one ran each statement.

**Services rotate their credentials without a restart.**
[`DbLogin`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/db_login.rb), and [the same in
Python](../../python/packages/jwallet_common/src/jwallet_common/db_login.py), fetches new credentials after about half an hour.
Connections with the old credentials are closed when they return to the pool, between transactions, never during one. Long-running
changefeed streams reconnect and resume from their last position. No service restarts, and no sidecar is needed.

**Vault outages are tolerated.** A service keeps its current credentials and retries at least every five seconds. They are valid
for another half an hour when it starts asking. If the outage lasts longer and the database rejects the service, it gets new
credentials as soon as Vault is back.

**Credentials can be revoked.** `vault.sh cut core` drops the users of a service and closes their open connections. Its pods get
new ones.

**Two components read through the money monitor,** which has credentials. KEDA needs the number of waiting webhooks, and Alloy
sends the [profile of the database](0034-we-can-see-which-code-is-busy.md) to Pyroscope. Neither can rotate a password while
running, and this way neither needs one.

**Vault stores no data that needs a backup.** It stores none of our secrets, only the configuration for creating new ones. If its
disk is lost, `vault.sh setup` recreates it from the files in this repository, and removes the users the lost instance had
created. Every release runs that script, so manual changes are reverted.

## Problems found

- **Historical reads fail for a new user.** Reports and the money checks read a few seconds in the past, to avoid contention with
  payments, and at that timestamp a newly created user does not exist yet. They would have failed for several seconds after every
  rotation. So each connection switches to the permanent database role (`SET ROLE ruby_core`).
- **A changefeed stops when its owner is dropped.** The one that fills ClickHouse is started by a service and would have stopped
  within the hour. It is now owned by the role.
- **Creating a user waited for the slowest transaction.** Granting the role waited until every open transaction had ended, 8.6
  seconds in our test. `allow_role_memberships_to_change_during_transaction` reduces it to 0.07.
- **Connections outlive their user.** Dropping a user does not close its open streams. So login is disabled first, then its
  connections are cancelled, and then the user is dropped.
- **Python's connection pool pauses for a second** when it finds an invalid connection. So pools now replace their connections as
  soon as new credentials arrive: the slowest read during a rotation went from 1.1 seconds to 25 ms.

## Verification

On a real single-machine k3s cluster with the mesh, with 10 requests a second through the website's servers (drills and results
are in the [scorecard](../scorecard.md#expiring-database-credentials)):

| | requests | retried | payments lost |
|---|---|---|---|
| Upgrade from the previous version: the database restarts with certificates | 3,222 | 76, in the 55 seconds the only database server was down | 0 of 968 |
| The next release | 999 | 1 | 0 of 332 |
| Credentials valid for 40 seconds, Vault killed, all credentials of core revoked, core and edge-api released | 948 | 0 | 0 of 310 |
| Rollback to the release without Vault, and upgrade again | 2,245 | 0 | 0 of 665 |

Also tested: a restore from a backup (services back after 97 seconds, ledger balanced), a certificate renewal without a restart,
and Vault with an empty disk (issuing credentials again after 20 seconds).

`make login-drill` repeats this on one machine with credentials valid for 12 seconds, and tests unauthorized access: with another
service's token, a forged token, a token for a different audience, guessed passwords, and as root. It also stops Vault for 24
seconds, twice the lifetime of the credentials. Existing connections kept working: 0 of 3,589 transactions failed, and 31 of 1,519
in the 2.8 seconds after Vault was back and the connections had to be replaced.

## Cost

- **No measurable latency.** The median was 58.9 ms with Vault and 58.3 without, on the same cluster at 10 requests a second. Each
  process calls Vault twice an hour, never during a payment.
- **Database load:** creating a user takes 0.07 seconds and dropping one 0.05, twice an hour for each of about 15 processes.
- **One more component to run:** one pod, which used 57 MB of memory after an hour of these tests.
- **A database restart** when this is first enabled. With one server that means about a minute of downtime.

## Not chosen

- **OpenBao**, the open source fork of Vault, has the same API, and its licence (MPL 2.0) has no such restriction. Vault's (BSL
  1.1) forbids only offering Vault itself as a commercial service. Vault is better known and documented. Switching would mean
  changing one image.
- **A password for each service in a Secret,** rotated manually or by a job. Every replica shares it, and it stays valid until
  somebody rotates it.
- **Certificates for each service instead of passwords,** from cert-manager. CockroachDB supports them, but access would last as
  long as the certificate, which cannot be revoked early.
- **Vault's agent or a sidecar in every pod.** About 15 more containers. It can write a new password into a file, but the service
  still has to replace its connections itself, which is the harder part.
- **Logging in with the mesh's certificate.** CockroachDB does not see it, because the proxy terminates TLS before the connection
  arrives.

## Consequences

- A new service that uses the database needs a line in `logins.txt`. `check-mesh.py` fails without one.
- SQL that a service runs is run by its role. `session_user` shows which pod it was.
- Whoever can read the Secrets of the namespace can open Vault: its key is in one, because a single machine without a cloud
  account has no better place for it. With a cloud account, Vault can use its key service (`seal "awskms"`) and the Secret is no
  longer needed.
- Vault runs as a single instance. High availability would need three instances, for a component whose outage the services
  tolerate for half an hour.
- Temporal's Postgres password and the services' tokens for core still do not expire.
- The database's certificate lasts a year. `secrets.sh` replaces it in the last three months, and an alert fires in the last one.
