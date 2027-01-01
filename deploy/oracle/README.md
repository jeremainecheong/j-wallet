# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/landmark-dark.svg"><img src="../../docs/images/icons/landmark-light.svg" width="26" alt=""></picture> Free hosting on Oracle Cloud

The public demo on Oracle Cloud's Always Free server: website, backend and databases on one machine, over HTTPS, at a free
address. It costs nothing: `jw-oracle` only requests resources within the free allowance (or, with `--trial`, uses the trial
credit, which cannot charge the card unless the account is upgraded).

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/oracle-dark.svg"><img src="../../docs/images/oracle-light.svg" width="100%" alt="The live demo on Oracle Cloud in Singapore. A browser resolves the server through DuckDNS and connects over HTTPS or HTTP/3. Inside a virtual cloud network with one public subnet, a security list allows only ports 22, 80 and 443. One Ubuntu server with Docker Compose runs Caddy, which has a Let's Encrypt certificate and routes /v1 to edge_api and everything else to web. Behind it run all other services, the databases and a simulated Stripe. A laptop deploys by sending the code over SSH, and the server builds the images."></picture>

| | Always Free allowance | Used here |
| --- | --- | --- |
| Arm server (`VM.Standard.A1.Flex`) | 2 cores, 12 GB of memory | all of it |
| Disk | 200 GB | 100 GB |
| Address, HTTPS certificate | | an address from Oracle, a name from DuckDNS, a certificate from Let's Encrypt, all free |

Checked 2026-12-30: [Oracle's Always Free page](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm).

## Prerequisites

1. **An Oracle account**, at [oracle.com/cloud/free](https://www.oracle.com/cloud/free/). Choose the home region carefully
   (Singapore here), because free servers are available only in that region. Oracle verifies your identity with a credit card, or
   a debit card without a PIN; prepaid and virtual cards are refused. Do not press "Upgrade": free accounts cannot be charged.
2. **Oracle's command line tool** on the laptop: `brew install oci-cli`.

## Deploy

```sh
deploy/oracle/bin/jw-oracle up       # opens the browser to sign in, then gets the server and prints its address
```

Free servers are often out of capacity. `up` retries every 90 seconds until one is available. Leave it running, or stop it and try
at another time of day.

**If no free server is available,** `jw-oracle --trial up` creates a regular server with the $300 credit that every new account
has for 30 days. The first command can keep retrying at the same time. Put `--trial` in front of every command meant for the trial
server. Oracle deletes it when the trial ends, so before then run `deploy` on the free server, point the name at it, and run
`jw-oracle --trial destroy`.

For a shorter address than `1-2-3-4.sslip.io`, sign in at [duckdns.org](https://www.duckdns.org/), add a name and set its "current
ip" to the one `up` printed. Then:

```sh
deploy/oracle/bin/jw-oracle deploy jwallet.duckdns.org   # or no name, for the sslip.io address
```

The first deploy builds everything on the server, which takes a while. It continues if the laptop sleeps, and `jw-oracle follow`
shows its progress again. Later, `jw-oracle deploy` releases the newest commit: the site stays up during the build, is down
briefly while the services restart, and then the demo is unavailable for ten to twenty minutes while its data is rebuilt.

Before the release, the new core goes through [shadow testing](../../test/shadow/README.md): the old and new versions each get a
private copy of the database and the same live requests, and every answer is compared. Simulated customers add traffic, because a
demo has little. If one answer differs, the release stops and the running version stays. If the difference is intended, add it to
[`deploy/shadow/expected.yml`](../shadow/expected.yml), or deploy with `SHADOW=0`.

Use the DuckDNS name for any long-term deployment. Let's Encrypt limits the number of certificates per domain and counts all
sslip.io addresses together, so it sometimes refuses one.

## Public access

The demo runs in shared mode ([ruby/demo/README.md](../../ruby/demo/README.md), "Public deployment"): anyone can enter as the
buyer, the shop or the back office, only test money moves, no visitor's email address is stored, and the data resets at 4 am
Singapore time. Only ports 22 (SSH, by key), 80 and 443 are open. The databases, Kafka, Temporal and the Stripe fake's controls
are reachable only from the server itself.

## Operations

- **Reclaimed servers.** Oracle may reclaim idle free servers: under 20% of processor, network *and* memory for 7 days. jwallet's
  memory use stays above that. There are no backups, because the demo is rebuilt every night. To restore it, run `jw-oracle up`
  and `deploy`.
- **After the 30-day trial** Oracle keeps Always Free servers and deletes the rest. This server is within the allowance.
- **State files.** `.state/` holds the server's SSH key and address, and is not in git. Without it you cannot connect to the
  server: delete the server in Oracle's console and create a new one.
- **Low memory.** `jw-oracle fraud-watch off` stops Flink's cross-payment fraud detection and keeps it off in later deploys, which
  frees about 1.3 GB. Every payment is still checked individually. `fraud-watch on` starts it again. It also runs on the free Arm
  server, but the first build there is slow, because Flink's Python has to be compiled.
- **Other servers.** `box/setup.sh` and `box/release.sh NAME` need only Ubuntu, Docker and about 8 GB of memory, so they work on
  any host.

`jw-oracle` without arguments lists the other commands. `test/run.sh` tests `up` and `destroy` without an Oracle account.
