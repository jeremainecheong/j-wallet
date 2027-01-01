# <picture><source media="(prefers-color-scheme: dark)" srcset="../images/icons/landmark-dark.svg"><img src="../images/icons/landmark-light.svg" width="26" alt=""></picture> Where it runs

The same containers run in four places, and the code is the same in all of them.

| | Oracle Cloud | AWS | Kubernetes, several copies | Your computer |
| --- | --- | --- | --- | --- |
| **For** | The [live demo](https://j-wallet.duckdns.org/demo) | A private or public box of your own | Losing a machine without losing a payment | Building it |
| **Runs on** | Docker Compose | k3s on one EC2 server | Three machines or more | Docker Compose or kind |
| **HTTPS** | Caddy, Let's Encrypt | Traefik, Let's Encrypt | The cluster's own | None |
| **Backups** | None: it starts afresh every night | S3, every 15 minutes | S3, every 15 minutes | None |
| **Costs** | $0 | About $57 a month, $7 while stopped | Three servers or more | $0 |
| **Command** | `jw-oracle up` | `jw-aws up` | `make copies` to try it | `make demo` |
| **State** | Live | Ready, never created on a real account | Tested on a local cluster | |
| **Guide** | [`deploy/oracle`](../../deploy/oracle/README.md) | [`deploy/aws`](../../deploy/aws/README.md) | [`deploy/k8s`](../../deploy/k8s/README.md) | [Run it](../../README.md#run-it) |

## Which part runs where

We release the live demo by hand, and it is currently a few releases behind the code, at [pull request 227](https://github.com/jeremainecheong/j-wallet/pull/227). "Next release" means that it is
in the code and in `make demo`, and not on the live demo yet.

| Part | Live demo | Your computer | Kubernetes |
| --- | --- | --- | --- |
| The platform, the sealed log, fixed event shapes, feature switches, the map at `/engineering` | Yes | `make demo` | Yes |
| [Reports in ClickHouse](0032-reports-from-clickhouse.md) | Next release | `make demo` | Yes |
| [Fraud patterns in Flink](0028-fraud-across-payments.md), `/demo/thief` | Next release | `make demo` | `components/fraud-watch` |
| [Permissions in Cedar](0033-who-may-do-what-is-in-one-place.md) | Next release | `make demo` | Yes |
| Recorded runs: `/demo/race`, `/demo/region`, `/demo/cells` | Next release | `make demo` | |
| Automatic top-ups that start at once. Until then a top-up can wait for the next sweep | Next release | `make demo` | Yes |
| [Dashboards, logs, traces](../../observability/README.md) and [profiles](0034-we-can-see-which-code-is-busy.md) | No | `make observe` | `overlays/k3s` |
| [Data lake](0040-a-lake-for-all-of-history.md) | No | `make lake` | `components/lake` |
| [Shadow testing](0031-a-new-version-must-give-the-same-answers.md) | No | `deploy/shadow/try.sh` | |
| [Ledger engine](0029-a-ledger-engine-of-our-own.md) | No | `make engine` | |
| [Three regions](0035-losing-a-region-loses-nothing.md), simulated | No | `make regions` | |
| [Cells](0037-cells.md) | No | `make cells-up` | |
| [Service mesh](0030-services-prove-who-they-are.md) and [logins that expire](0039-database-logins-that-expire.md) | No | | Yes |
| [Workers that follow their queues](0036-workers-follow-their-queues.md) | No | | `components/autoscale` |
| [Gradual releases](0038-new-versions-prove-themselves.md) | No | | `components/canary` |

`overlays/k3s-everything` switches on all of the Kubernetes column at once. What that costs is in the [scorecard](../scorecard.md#everything-at-once). All Kubernetes runs so far were on one machine.

## Oracle Cloud

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/oracle-dark.svg"><img src="../images/oracle-light.svg" width="100%" alt="The live demo on Oracle Cloud in Singapore. A browser finds the server through DuckDNS and reaches it over HTTPS and HTTP/3. Inside a virtual cloud network with one public subnet, a security list lets in ports 22, 80 and 443 only. One Ubuntu server with Docker Compose runs Caddy, which has a Let&#x27;s Encrypt certificate and sends /v1 to edge_api and everything else to web, and behind it every other service, the databases and a pretend Stripe. A laptop deploys by sending the code over SSH, and the server builds the images itself."></picture>

1. DuckDNS gives the server a free name.
2. The browser connects over HTTPS or HTTP/3. The security list lets in ports 22, 80 and 443 and nothing else.
3. Caddy keeps the certificate valid, sends `/v1` to `edge_api` and everything else to `web`. The databases cannot be reached from outside.
4. A deploy sends the code over SSH, and the server builds its own images. So there is no registry to pay for, and they are always
   built for the server's processor.

The drawing shows the Always Free server. Oracle had none left in Singapore when the demo went online, so for now it runs on an ordinary
server with 2 cores and 16 GB from the trial credit (`jw-oracle --trial`), set up the same way.

## AWS

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/aws-dark.svg"><img src="../images/aws-light.svg" width="100%" alt="jwallet on AWS. Visitors reach an Elastic IP through an internet gateway into a VPC with one public subnet, where a security group lets in ports 80 and 443. One EC2 Graviton server runs k3s, a small Kubernetes: Traefik with a Let&#x27;s Encrypt certificate, web, edge_api, core, the workers, CockroachDB, Kafka, Redis and Temporal on an encrypted EBS disk. The person who runs it connects through Systems Manager, so SSH is not open. CockroachDB backs up to a private S3 bucket every 15 minutes, and AWS Budgets sends an email before it costs too much."></picture>

1. Visitors reach a fixed address. Only the website, `/v1` and Stripe's webhooks are routed; the operations console is not.
2. k3s is a whole Kubernetes in one program, so the same manifests work here and on a large cluster.
3. Databases run on the server, on an encrypted disk. That is what keeps the price down, and why backups matter.
4. CockroachDB writes a full backup every day and changes every 15 minutes, kept 14 days.
5. OpenTofu creates all of it. Whoever runs it connects through Systems Manager, so SSH is not open to the internet.

A closed box is the same without the fixed address, the open ports and the bucket. It stops itself when forgotten.

## Kubernetes with several copies

<picture><source media="(prefers-color-scheme: dark)" srcset="../images/copies-dark.svg"><img src="../images/copies-light.svg" width="100%" alt="Running several copies on Kubernetes. A load balancer spreads visitors over two to four copies of web, edge_api and core, which Kubernetes adds when their processors pass 600 millicores. edge_api finds every copy of core through a headless service and takes turns. Core knows three CockroachDB servers, each on its own machine; every row is on all three and a commit needs two, so losing one loses nothing."></picture>

[`components/copies`](../../deploy/k8s/components/copies) turns the single-copy setup into this one. What happens when a copy dies is
under [Staying right when things break](reliability.md#several-copies). Three regions instead of three
servers in one are ready and practised on one computer, but not part of any of these setups ([0035](0035-losing-a-region-loses-nothing.md)).
