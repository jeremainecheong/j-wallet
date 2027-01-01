# 0039. Database logins last an hour, and belong to one process

Status: accepted (2027-01-01). For Kubernetes; Docker Compose, and the live demo that runs on it, stay as they are.

## Context

The mesh decides which services reach the database ([ADR 0030](0030-services-prove-who-they-are.md)). The database itself asked nothing:
CockroachDB ran in its insecure mode, where a name is enough and there are no passwords. Whoever got past the mesh, or into one pod that may
use the database, could say "root" and own the books.

The usual answer is a password for each service, in a Secret. Such a password never ends. It is the same in every copy of a service, ends up in
backups, shells and logs, and is hardly ever changed, because changing it means restarting everything at the right moment.

## Decision

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/logins-dark.svg"><img src="../images/logins-light.svg" width="100%" alt="How a service gets into the database on Kubernetes. 1: Kubernetes gives each pod a token that says which service it is. 2: the pod shows it to Vault. 3: Vault asks Kubernetes whether the token is real. 4: Vault makes a user in CockroachDB for this pod alone, with the rights of the service&#x27;s role, and gives the pod its password. 5: the pod connects with it. After half an hour the pod does the same again while people pay, and after an hour CockroachDB drops the first user. An old or guessed password is refused."></picture>

**The database asks everybody.** CockroachDB runs with certificates. Only scripts inside its own pod are root.

**Nobody has a permanent password.** [Vault](https://developer.hashicorp.com/vault) makes a user for each pod when it starts, such as `core-1798749277-abc123`, with a password
that lasts an hour. The pod proves which service it is with the token Kubernetes gives it, which Vault checks with Kubernetes. The new user is a
member of the database role that service always had, and
[`logins.txt`](../../deploy/k8s/components/vault/logins.txt) is the whole list. Two copies of core are two users, so the database's own log says which one did what.

**Services replace it themselves, while they work.** [`DbLogin`](../../ruby/gems/jwallet-shared/lib/jwallet/shared/db_login.rb), and
[the same in Python](../../python/packages/jwallet_common/src/jwallet_common/db_login.py), fetches the next login after about half an hour. Connections made with the
old one are closed when they come back to the pool, between transactions, never inside one. The long streams that seal the ledger go on
from the last moment they saw. No service restarts, and nothing runs beside it in the pod.

**Vault may be away.** A service keeps what it has and goes on asking, at least every five seconds. It has half an hour left when it starts asking. If
that was not enough and the database refuses it, it gets a new login the moment Vault is back.

**A login can be ended.** `vault.sh cut core` drops the users of a service and the connections they have open. Its pods get new ones.

**Two others ask the money monitor,** which has a login. KEDA wants to know how many webhooks wait, and Alloy brings the
[profile of the database](0034-we-can-see-which-code-is-busy.md) to Pyroscope. Neither can change its password while it runs, and now neither needs one.

**Vault holds nothing we would miss.** It keeps no secret of ours, only the way to make new ones. If its disk is lost, `vault.sh setup` starts it again from the files in
this repository, and takes away the users the lost one had made. Every release runs that script, so whatever somebody changed by hand is put right.

## What we ran into

- **A user made a second ago did not exist five seconds ago.** Reports and the money checks read a moment in the past, so as not to disturb payments, and
  CockroachDB then says that the user does not exist. After every change they would have failed for some seconds. So each connection does
  its work as the database role (`SET ROLE ruby_core`), which has always existed.
- **A changefeed ends with the user who started it.** The one that fills ClickHouse is started by a service. It would have stopped within the hour, and it now belongs to the role
  for the same reason.
- **A new user waited for the slowest transaction.** Giving a user its role waited until every open transaction had ended, 8.6 seconds in our try.
  `allow_role_memberships_to_change_during_transaction` makes it 0.07.
- **A connection outlives its user.** Dropping a user does not end a stream that is open. So the user is
  first forbidden to log in, then its connections are cancelled, and then it is dropped.
- **Python's pool pauses for a second** when it finds a connection that is no good any more. So pools are told to replace theirs as soon as there is a new login: the slowest
  read around a change went from 1.1 seconds to 25 ms.

## Checked

On a real single-machine k3s cluster with the mesh, with 10 requests a second going through the website's servers (the drills and the numbers are in the
[scorecard](../scorecard.md#expiring-database-credentials)):

| | requests | sent again | payments missing |
|---|---|---|---|
| Released over the version before it: the database restarts with certificates | 3,222 | 76, in the 55 seconds the only database server was away | 0 of 968 |
| The next release | 999 | 1 | 0 of 332 |
| Logins of 40 seconds, Vault killed, every login of core ended, core and edge-api released | 948 | 0 | 0 of 310 |
| Back to the release without Vault, and forward again | 2,245 | 0 | 0 of 665 |

Also there: a restore from a backup (services back after 97 seconds, the books balance), a new certificate without a restart, and Vault with an empty disk
(giving out logins again after 20 seconds).

`make login-drill` does it on one machine with logins of 12 seconds, and tries to get in where nobody should: with the token of another service, a forged one,
one meant for somebody else, by guessing, as root. It also takes Vault away for 24 seconds, twice as long as a login lasts. The connections there were
went on: 0 of 3,589 transactions failed, and 31 of 1,519 in the
2.8 seconds after Vault was back and they had to change.

## What it costs

- **Speed: none that we could see.** Half of all requests were answered within 58.9 ms with Vault, and 58.3 without, on the same cluster at 10 a second.
  Vault is asked twice an hour by each process, never while somebody waits to pay.
- **Work for the database:** a new user takes it 0.07 seconds and dropping one 0.05, twice an hour for each of some 15 processes.
- **One more thing to run:** one pod, which used 57 MB of memory after an hour of all this.
- **A restart of the database** the day this is switched on. With one server that is a minute without it.

## Not chosen

- **OpenBao**, the open source fork of Vault, speaks the same language, and its licence (MPL 2.0) has no conditions. Vault's (BSL 1.1) forbids only selling Vault itself as a
  service. We took the one that is known and documented better. Moving means changing one image.
- **A password for each service in a Secret,** changed by hand or by a job. Every copy shares it, and it works until somebody remembers to change it.
- **Certificates for each service instead of passwords,** from cert-manager. CockroachDB takes them, but names would last as long as the certificate, and there is no
  way to end one early.
- **Vault's agent or a sidecar in every pod.** Some 15 more containers. It can write a new password into a file, but the service still has to change its
  connections by itself, which is the hard half.
- **Letting the mesh's certificate log in.** CockroachDB does not see it: the proxy takes it off before the connection arrives.

## Consequences

- A new service that uses the database needs a line in `logins.txt`. `check-mesh.py` fails without one.
- SQL that a service runs is run by its role. Look at `session_user` to see which pod it was.
- Whoever can read the Secrets of the namespace can open Vault: its key is in one, because a single machine without a cloud account has no better place for it. With one, Vault
  takes its key from there (`seal "awskms"`) and the Secret goes away.
- Vault runs once. A second copy would need three of them to agree, for something the services can do without for half an hour.
- Temporal's Postgres password and the services' tokens for core still last until somebody changes them.
- The database's certificate lasts a year. `secrets.sh` replaces it in the last three months, and an alert rings in the last one.
