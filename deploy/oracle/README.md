# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/landmark-dark.svg"><img src="../../docs/images/icons/landmark-light.svg" width="26" alt=""></picture> jwallet online for free

The shared demo on Oracle Cloud's Always Free server: website, backend and databases together, over HTTPS, at a free
address. Nothing here can cost money: `jw-oracle` only ever asks for the free allowance (or, with `--trial`, spends the
trial's credit, which cannot reach the card unless the account is upgraded).

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/oracle-dark.svg"><img src="../../docs/images/oracle-light.svg" width="100%" alt="The live demo on Oracle Cloud in Singapore. A browser finds the server through DuckDNS and reaches it over HTTPS and HTTP/3. Inside a virtual cloud network with one public subnet, a security list lets in ports 22, 80 and 443 only. One Ubuntu server with Docker Compose runs Caddy, which has a Let&#x27;s Encrypt certificate and sends /v1 to edge_api and everything else to web, and behind it every other service, the databases and a pretend Stripe. A laptop deploys by sending the code over SSH, and the server builds the images itself."></picture>

| | Always Free allowance | What this uses |
| --- | --- | --- |
| Arm server (`VM.Standard.A1.Flex`) | 2 cores, 12 GB of memory | all of it |
| Disk | 200 GB | 100 GB |
| Address, HTTPS certificate | | an address from Oracle, a name from DuckDNS, a certificate from Let's Encrypt, all free |

Checked 2026-12-30: [Oracle's Always Free page](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm).

## Once, by hand

1. **An Oracle account**, at [oracle.com/cloud/free](https://www.oracle.com/cloud/free/). Pick the home region with
   care (Singapore here): free servers exist only there. Oracle checks who you are with a credit card, or a debit card
   without a PIN; prepaid and virtual cards are refused. Do not press "Upgrade": free accounts cannot be charged.
2. **Oracle's command line tool** on the laptop: `brew install oci-cli`.

## Put it online

```sh
deploy/oracle/bin/jw-oracle up       # opens the browser to sign in, then gets the server and prints its address
```

Free servers run out. `up` asks again every 90 seconds until there is one; leave it running, or stop it and try at
another time of day.

**No free server, and no time to wait?** `jw-oracle --trial up` gets an ordinary one from the $300 credit every new account
has for 30 days, beside the first command, which can go on asking. Put `--trial` in front of
every command meant for it. Oracle deletes it when the trial ends, so before then: `deploy` to the free server, point the
name at it, and `jw-oracle --trial destroy`.

For a nicer address than `1-2-3-4.sslip.io`, sign in at [duckdns.org](https://www.duckdns.org/), add a name and set
its "current ip" to the one `up` printed. Then:

```sh
deploy/oracle/bin/jw-oracle deploy jwallet.duckdns.org   # or no name, for the sslip.io address
```

The first deploy builds everything on the server, which takes a while. It carries on if the laptop sleeps; `jw-oracle
follow` picks it up again. Later, `jw-oracle deploy` puts the newest commit online: the site stays up while it builds,
is away for a moment as the services change over, and then keeps the demo's doors shut for ten to twenty minutes while its world
is made afresh.

Before anything changes, the new core is [tried on what the running one is being asked](../../test/shadow/README.md): both work on a
private copy of the database, and every answer is compared. Some made-up customers come by meanwhile, because a demo is quiet. If one
answer differs, the release stops there and the running version stays. When the difference is meant, write it into
[`deploy/shadow/expected.yml`](../shadow/expected.yml), or deploy with `SHADOW=0`.

Use the DuckDNS name for anything lasting. Let's Encrypt limits how many certificates one domain gets, and counts
everybody's sslip.io addresses together, so now and then it may refuse one.

## What visitors get

The demo as strangers should meet it ([ruby/demo/README.md](../../ruby/demo/README.md), "Putting it online"): anyone walks
in as the buyer, the shop or the back office, only invented money moves, no visitor's email address is kept, and the
world starts over at 4 am Singapore time. Only ports 22 (SSH, by key), 80 and 443 are open. The databases, Kafka,
Temporal and the controls of the Stripe fake are reachable from the server alone.

## Good to know

- **Losing the server.** Oracle may take back free servers that sit idle: under 20% of processor, network *and* memory for
  7 days. jwallet's own memory use keeps it above that. There are no backups, because the demo is rebuilt every night
  anyway: `jw-oracle up` and `deploy` bring it back.
- **After the 30-day trial** Oracle keeps Always Free servers and deletes the rest. This one is within the allowance.
- **Files.** `.state/` holds the server's SSH key and address, and is not in git. Lose it and you can no longer get in;
  delete the server in Oracle's console and start again.
- **Short of memory?** `jw-oracle fraud-watch off` stops Flink's look across payments at once, and keeps it off through later
  deploys. That gives back about 1.3 GB. Every payment is still checked by itself. `fraud-watch on` brings it back.
  It runs on the free Arm server too, but its first build there is slow: Flink's Python has to be compiled.
- **Another server.** `box/setup.sh` and `box/release.sh NAME` need only Ubuntu, Docker and about 8 GB of memory, so they
  work anywhere.

`jw-oracle` alone lists the other commands. `test/run.sh` rehearses `up` and `destroy` with no account.
