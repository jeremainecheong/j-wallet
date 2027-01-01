# <picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/icons/landmark-dark.svg"><img src="../../docs/images/icons/landmark-light.svg" width="26" alt=""></picture> AWS demo box

Two ways to run it: **closed**, for demos from your own laptop, and **public**, on the internet over HTTPS
([below](#on-the-internet-over-https)). Both are one EC2 instance running k3s with the whole jwallet stack. The closed one is
stopped when it is not in use, and stops automatically after a few hours. No EKS, RDS, MSK, NAT gateway or load balancer:
everything (CockroachDB, Kafka, Redis, Temporal, the Ruby and Python services, the web app) runs as pods on the one box.

<picture><source media="(prefers-color-scheme: dark)" srcset="../../docs/images/aws-dark.svg"><img src="../../docs/images/aws-light.svg" width="100%" alt="jwallet on AWS. Visitors reach an Elastic IP through an internet gateway into a VPC with one public subnet, where a security group lets in ports 80 and 443. One EC2 Graviton server runs k3s, a small Kubernetes: Traefik with a Let&#x27;s Encrypt certificate, web, edge_api, core, the workers, CockroachDB, Kafka, Redis and Temporal on an encrypted EBS disk. The person who runs it connects through Systems Manager, so SSH is not open. CockroachDB backs up to a private S3 bucket every 15 minutes, and AWS Budgets sends an email before it costs too much."></picture>

In closed mode nothing listens on the internet: the Kubernetes API (`:6443`) and the website (`:8080`) reach the laptop through
the SSH tunnel.

## What the closed box costs

Prices checked 2026-12-06, us-east-1, on-demand Linux. Other regions cost more; check the [EC2 pricing
page](https://aws.amazon.com/ec2/pricing/on-demand/) before changing `region`.

| Item | Running | Stopped |
| --- | --- | --- |
| t4g.xlarge (4 vCPU Graviton, 16 GiB) | $0.1344/hour | $0 |
| Public IPv4 address (auto-assigned, released on stop) | $0.005/hour | $0 |
| 40 GB gp3 root volume ($0.08/GB-month) | ~$0.0044/hour | $3.20/month |
| VPC, subnet, internet gateway, security group, IAM, Session Manager, Instance Connect | $0 | $0 |
| AWS Budget alert (no actions) | $0 | $0 |
| **Total** | **≈ $0.144/hour** | **$3.20/month** |

- 20 demo hours a month comes to about **$6/month**. `destroy` takes it to **$0**.
- Outbound traffic: the first 100 GB a month are free, far more than a demo uses.
- `cpu_credits = "standard"` (the default) means the burstable instance never bills surplus
  CPU credits; under sustained load it slows to its 40% baseline instead. Set `unlimited` for
  load tests and accept a possible extra $0.04 per vCPU-hour above baseline.
- `market = "spot"` cuts the instance line to roughly $0.05-0.08/hour (spot prices move). AWS
  may reclaim it; it then *stops*, the disk survives, and you start it again later.
- `bin/jw-aws cost` prints these figures for your volume size.

### Free credits and the free plan

New AWS accounts get $100 of credit at sign-up and up to $100 more for completing activities,
for six months. **An account on the Free plan can only launch the free-tier instance types**
(`t3.micro/small`, `t4g.micro/small`, `c7i-flex.large`, `m7i-flex.large`, ...), and those are
too small for this stack. To use a t4g.xlarge, upgrade the account to the Paid plan (Console →
Billing → Upgrade plan); remaining credits carry over and are spent first, so $100 of credit
covers about 690 running hours of the box above. Sources:
[free plans](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier-plans.html),
[EC2 free tier](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-free-tier-usage.html),
[IPv4 pricing](https://aws.amazon.com/vpc/pricing/).

## On the internet, over HTTPS

Set these in `terraform.tfvars` before the first `up`, then deploy:

```sh
instance_type = "t4g.large"
public_host   = "pay.example.com"   # a name in a domain you own
acme_email    = "you@example.com"   # Let's Encrypt writes here about the certificate
```

```sh
deploy/aws/bin/jw-aws up        # prints the DNS record to add: pay.example.com  A  <address>
deploy/aws/bin/jw-aws deploy    # builds, releases, then waits until https://pay.example.com answers
```

This adds a fixed address, ports 80 and 443, and a private S3 bucket for backups. Auto-stop is off.

| us-east-1, checked 2026-12-29 | On all month | Stopped |
| --- | --- | --- |
| t4g.large (2 vCPU Graviton, 8 GiB), $0.0672/hour | $49.06 | $0 |
| Fixed public address, $0.005/hour | $3.65 | $3.65 |
| 40 GB gp3 disk | $3.20 | $3.20 |
| Backups in S3 | under $1 | under $1 |
| **Total** | **about $57** | **about $7** |

- Singapore (`ap-southeast-1`) is about $70: the instance is $0.0848/hour and the disk $0.096/GB.
- A one-year commitment with nothing upfront takes the instance to $0.0421/hour, about $38 a month in all.
- Stopping the box overnight (12 hours a day) comes to about $32.
- The whole stack uses about 3 GB of memory when idle, so 4 GB instances are too small and 8 GB leaves
  room for a deploy, when old and new pods run together.
- Lightsail's 8 GB plan is about $43 in either region, but it bills while stopped and has no instance role for
  backups, so these scripts do not support it.

**What visitors can reach:** the web app, `/v1` and `/stripe/webhooks`. The ops console, Temporal and
CockroachDB are not published; `jw-aws consoles` opens them on your laptop.

**Test data only.** Test money is on and sign-in codes are shown on the page, so anyone can sign in as any user. Do not enter real
personal details.

**Stripe.** With no sandbox key in `.env` it uses the offline fake, whose payments and connected accounts
live on the box's disk (not in the backups). To use Stripe's own test site instead, put sandbox keys (`sk_test_`,
`pk_test_`) in `.env`, add a webhook in the Stripe sandbox to `https://<public_host>/stripe/webhooks`, and
put its `whsec_` secret in `STRIPE_WEBHOOK_SECRET`.

### Deploy and roll back

`jw-aws deploy` gives each release its own tag (time and commit). Each service keeps its old pod until the new one is ready. If
one does not become ready, the previous release is restored and the command fails.

```sh
deploy/aws/bin/jw-aws releases           # the last three; * is live
deploy/aws/bin/jw-aws rollback           # to the one before, or name one
```

Rolling back does not undo migrations, so they must also work with the previous version: [db/README.md](../../db/README.md).

### Backups

CockroachDB backs up to the bucket: a full backup once a day and an incremental one every 15 minutes, kept for 14 days. A deploy
with migrations takes a full backup first.

```sh
deploy/aws/bin/jw-aws backup check       # restore the newest copy beside the live data and check the ledger
deploy/aws/bin/jw-aws backup restore '2026-12-29 08:38:26'   # put the data back as it was then (UTC)
```

**Keep a copy of `deploy/aws/.state/keys.env` somewhere safe, such as a password manager.** Some columns are encrypted with a key
that exists only there and on the box; without it a backup cannot be read in full. For losing the box, and what a restore does not
cover, see [restore-the-database.md](../../docs/runbooks/restore-the-database.md).

## Prerequisites (on your laptop)

- [OpenTofu](https://opentofu.org/docs/intro/install/) 1.8+ (or Terraform 1.7+ with `TOFU=terraform`)
- AWS CLI v2, signed in to your account (`aws configure` or `aws sso login`), with rights to
  create EC2, VPC, IAM roles, SSM sessions and budgets
- The [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)
- bash 4 or later (`brew install bash` on a Mac), `ssh`, `openssl`, `git`, `kubectl`, and Docker with buildx

## Usage

```sh
cp deploy/aws/tofu/terraform.tfvars.example deploy/aws/tofu/terraform.tfvars   # set budget_email
deploy/aws/bin/jw-aws up        # creates everything; shows the plan and asks before applying
deploy/aws/bin/jw-aws deploy    # build arm64 images, import into k3s, apply, migrate
# demo at http://web.jwallet.localhost:8080 (also api., temporal., cockroach.)
deploy/aws/bin/jw-aws stop      # when done; only the disk bills while stopped
deploy/aws/bin/jw-aws start     # next time, then `jw-aws tunnel` to reach it again
deploy/aws/bin/jw-aws destroy   # delete everything, billing stops entirely
```

Other commands: `releases`, `rollback`, `consoles`, `status`, `extend HOURS`, `ssh`, `tunnel down`, `cost`, `help`.

### Auto-stop

The box powers itself off `auto_stop_hours` (default 4) after every boot. `jw-aws extend 3`
moves the deadline to three hours from now. Shutdown from inside the box *stops* the instance,
it never terminates it, so the data survives. Set `auto_stop_hours = 0` to turn this off.

### Access model

The closed box's security group has **no inbound rules**; the public one opens 80 and 443 only. `jw-aws` pushes a temporary SSH
key with EC2 Instance Connect (valid 60 seconds) and runs SSH through a Session Manager session, then forwards the kube API to
`127.0.0.1:6443` and Traefik to `127.0.0.1:8080`. `*.localhost` names resolve to your own machine in browsers, so the ingress
hosts from `deploy/k8s/overlays/k3s` work unchanged. The key, kubeconfig and SSH socket live in `deploy/aws/.state/`
(git-ignored).

Stripe cannot call a closed box, since nothing is public. For webhooks during a demo, run
`stripe listen --forward-to http://stripe.jwallet.localhost:8080/<stripe-bridge webhook path>`
on your laptop with the tunnel open.

### Deploy details

`jw-aws deploy` picks the overlay (`k3s-aws` or `public`, with `-fake` when it uses the Stripe fake), builds
its images for the box's platform with `deploy/k8s/scripts/build-images.sh`, and streams `docker save` over
SSH into `k3s ctr images import` (no registry, no ECR storage charge). It then writes the secrets
(`secrets.sh`) and runs `release.sh deploy`: data stores, backup, migrations, services, schedules.

## State and safety

- OpenTofu state is local (`deploy/aws/tofu/terraform.tfstate`, git-ignored). It holds resource
  ids, not secrets. Lose it and you must delete the resources by hand (all tagged
  `Project=j-wallet`), so keep the repo checkout or back the file up.
- The AMI and user data are ignored after creation, so a newer Amazon Linux never replaces a
  box holding demo data. `destroy` then `up` rebuilds from scratch.
- Instance metadata requires IMDSv2; the root volume is encrypted; the instance role can only
  talk to Systems Manager and, on a public box, write to the backup bucket. It cannot delete old
  versions there. Only CockroachDB's pod can use that role; a network policy blocks the others.
- `destroy` stops at a bucket that still holds backups. Set `delete_backups_on_destroy = true` and run
  `up` first if you want them gone as well.
- `.state/keys.env` holds the keys made for the box. Back it up; do not commit it.
- Stripe keys are sandbox keys (`sk_test_...`) only, held in a Kubernetes secret on the box.

## Tests

CI (`.github/workflows/ci-aws.yml`) runs `tofu fmt`, `tofu validate` and `tofu test`, which plans
against a mocked AWS provider and asserts the cost and safety properties above (no inbound
rules unless public, then only 80 and 443; private backups; stop-not-terminate, standard credits, gp3, spot stops on interruption, budget only with
an email). It also shellchecks `jw-aws` and the rendered user data. Nothing touches AWS.
