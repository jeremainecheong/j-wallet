# <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/landmark-dark.svg"><img src="../images/icons/landmark-light.svg" width="26" alt=""></picture> Hosting

The same containers run in four environments.

| | Oracle Cloud | AWS | Multi-replica Kubernetes | Local |
| --- | --- | --- | --- | --- |
| **For** | The [live demo](https://j-wallet.duckdns.org/demo) | A private or public server of your own | High availability | Development |
| **Runs on** | Docker Compose | k3s on one EC2 server | Three machines or more | Docker Compose or kind |
| **HTTPS** | Caddy, Let's Encrypt | Traefik, Let's Encrypt | Provided by the cluster | None |
| **Backups** | None, resets every night | S3, every 15 minutes | S3, every 15 minutes | None |
| **Costs** | $0 | About $57 a month, $7 while stopped | Three servers or more | $0 |
| **Command** | `jw-oracle up` | `jw-aws up` | `make copies` to try it | `make demo` |
| **State** | Live | Ready, but never deployed to a real account | Tested on a local cluster | |
| **Guide** | [`deploy/oracle`](../../deploy/oracle/README.md) | [`deploy/aws`](../../deploy/aws/README.md) | [`deploy/k8s`](../../deploy/k8s/README.md) | [Getting started](../../README.md#getting-started) |

## Feature availability

The live demo is released manually and currently runs [pull request 227](https://github.com/jeremainecheong/j-wallet/pull/227). "Next release" means that a feature is
in the code and in `make demo`, but not on the live demo yet.

| Feature | Live demo | Local | Kubernetes |
| --- | --- | --- | --- |
| Core platform, signed log, event schemas, feature flags, system map at `/engineering` | Yes | `make demo` | Yes |
| [ClickHouse reports](0032-reports-from-clickhouse.md) | Next release | `make demo` | Yes |
| [Flink fraud detection](0028-fraud-across-payments.md), `/demo/thief` | Next release | `make demo` | `components/fraud-watch` |
| [Cedar permissions](0033-who-may-do-what-is-in-one-place.md) | Next release | `make demo` | Yes |
| Recorded runs: `/demo/race`, `/demo/region`, `/demo/cells` | Next release | `make demo` | |
| Immediate automatic top-ups. Until then, a top-up may wait for the next sweep | Next release | `make demo` | Yes |
| [Dashboards, logs, traces](../../observability/README.md) and [profiles](0034-we-can-see-which-code-is-busy.md) | No | `make observe` | `overlays/k3s` |
| [Data lake](0040-a-lake-for-all-of-history.md) | No | `make lake` | `components/lake` |
| [Shadow testing](0031-a-new-version-must-give-the-same-answers.md) | No | `deploy/shadow/try.sh` | |
| [Ledger engine](0029-a-ledger-engine-of-our-own.md) | No | `make engine` | |
| [Multi-region database](0035-losing-a-region-loses-nothing.md), simulated | No | `make regions` | |
| [Cells](0037-cells.md) | No | `make cells-up` | |
| [Service mesh](0030-services-prove-who-they-are.md) and [expiring database credentials](0039-database-logins-that-expire.md) | No | | Yes |
| [Queue-based autoscaling](0036-workers-follow-their-queues.md) | No | | `components/autoscale` |
| [Canary releases](0038-new-versions-prove-themselves.md) | No | | `components/canary` |

`overlays/k3s-everything` enables everything in the Kubernetes column. Its capacity is in the [scorecard](../scorecard.md#full-system-failure-test). All Kubernetes tests so far ran on one machine.

## Oracle Cloud

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/oracle-dark.svg"><img src="../images/oracle-light.svg" width="100%" alt="The live demo on Oracle Cloud in Singapore. A browser finds the server through DuckDNS and reaches it over HTTPS and HTTP/3. Inside a virtual cloud network with one public subnet, a security list lets in ports 22, 80 and 443 only. One Ubuntu server with Docker Compose runs Caddy, which has a Let&#x27;s Encrypt certificate and sends /v1 to edge_api and everything else to web, and behind it every other service, the databases and a pretend Stripe. A laptop deploys by sending the code over SSH, and the server builds the images itself."></picture>

1. DuckDNS provides a free domain name.
2. Browsers connect over HTTPS or HTTP/3. The security list only allows ports 22, 80 and 443.
3. Caddy manages the certificate and routes `/v1` to `edge_api` and everything else to `web`. The databases are not reachable from outside.
4. A deployment sends the code over SSH, and the server builds the images. This avoids registry costs and always
   matches the server's processor architecture.

The diagram shows the Always Free server. None were available in Singapore when the demo launched, so it currently runs on a standard
server with 2 cores and 16 GB, paid with trial credit (`jw-oracle --trial`). The setup is the same.

## AWS

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/aws-dark.svg"><img src="../images/aws-light.svg" width="100%" alt="jwallet on AWS. Visitors reach an Elastic IP through an internet gateway into a VPC with one public subnet, where a security group lets in ports 80 and 443. One EC2 Graviton server runs k3s, a small Kubernetes: Traefik with a Let&#x27;s Encrypt certificate, web, edge_api, core, the workers, CockroachDB, Kafka, Redis and Temporal on an encrypted EBS disk. The person who runs it connects through Systems Manager, so SSH is not open. CockroachDB backs up to a private S3 bucket every 15 minutes, and AWS Budgets sends an email before it costs too much."></picture>

1. Visitors connect to a fixed IP address. Only the website, `/v1` and Stripe's webhooks are public. The operations console is not.
2. k3s is a lightweight Kubernetes distribution, so the same manifests also work on a large cluster.
3. Databases run on the same server, on an encrypted disk. This keeps costs low, but makes backups essential.
4. CockroachDB takes a full backup daily and incremental backups every 15 minutes, kept for 14 days.
5. OpenTofu creates all resources. Operators connect through Systems Manager, so SSH is not exposed to the internet.

A private server omits the fixed IP address, open ports and backup bucket, and shuts down automatically after a few hours.

## Multi-replica Kubernetes

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/copies-dark.svg"><img src="../images/copies-light.svg" width="100%" alt="Running several copies on Kubernetes. A load balancer spreads visitors over two to four copies of web, edge_api and core, which Kubernetes adds when their processors pass 600 millicores. edge_api finds every copy of core through a headless service and takes turns. Core knows three CockroachDB servers, each on its own machine; every row is on all three and a commit needs two, so losing one loses nothing."></picture>

[`components/copies`](../../deploy/k8s/components/copies) adds replicas to the standard setup. For failure behaviour, see
[Reliability](reliability.md#replication). A multi-region database
has been tested on one computer, but is not part of any of these setups ([0035](0035-losing-a-region-loses-nothing.md)).
