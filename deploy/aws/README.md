# AWS demo box

One EC2 instance running k3s with the whole J-Wallet stack, for demos and soak tests. It is
stopped whenever it is not in use, and it stops itself after a few hours if you forget.
No EKS, RDS, MSK, NAT gateway, load balancer or Elastic IP: everything (CockroachDB, Kafka,
Redis, Temporal, the Ruby and Python services, the web app) runs as pods on the one box.

```
your laptop ──ssh over SSM──▶ EC2 t4g.xlarge (no inbound ports)
  :6443  kube API               └─ k3s
  :8080  Traefik ingress             ├─ cockroach, kafka, redis, temporal(+postgres)
                                     └─ core, orchestrator, stripe-bridge, edge-api, web, ...
```

## What it costs

Prices checked 2026-12-06, us-east-1, on-demand Linux. Other regions are dearer; check the
[EC2 pricing page](https://aws.amazon.com/ec2/pricing/on-demand/) before changing `region`.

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

## Prerequisites (on your laptop)

- [OpenTofu](https://opentofu.org/docs/intro/install/) 1.8+ (or Terraform 1.7+ with `TOFU=terraform`)
- AWS CLI v2, signed in to your account (`aws configure` or `aws sso login`), with rights to
  create EC2, VPC, IAM roles, SSM sessions and budgets
- The [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)
- `ssh`, `kubectl`, and Docker with buildx (only for `deploy`)

## Use it

```sh
cp deploy/aws/tofu/terraform.tfvars.example deploy/aws/tofu/terraform.tfvars   # set budget_email
deploy/aws/bin/jw-aws up        # creates everything; shows the plan and asks before applying
deploy/aws/bin/jw-aws deploy    # build arm64 images, import into k3s, apply, migrate
# demo at http://web.jwallet.localhost:8080 (also api., temporal., cockroach.)
deploy/aws/bin/jw-aws stop      # when done; only the disk bills while stopped
deploy/aws/bin/jw-aws start     # next time, then `jw-aws tunnel` to reach it again
deploy/aws/bin/jw-aws destroy   # delete everything, billing stops entirely
```

Other commands: `status`, `extend HOURS`, `ssh`, `tunnel down`, `cost`, `help`.

### Auto-stop

The box powers itself off `auto_stop_hours` (default 4) after every boot. `jw-aws extend 3`
moves the deadline to three hours from now. Shutdown from inside the box *stops* the instance,
it never terminates it, so the data survives. Set `auto_stop_hours = 0` to turn this off.

### Access model

The security group has **no inbound rules**. `jw-aws` pushes a throwaway SSH key with EC2
Instance Connect (valid 60 seconds) and runs SSH through a Session Manager session, then
forwards the kube API to `127.0.0.1:6443` and Traefik to `127.0.0.1:8080`. `*.localhost` names
resolve to your own machine in browsers, so the ingress hosts from `deploy/k8s/overlays/k3s`
work unchanged. The key, kubeconfig and SSH socket live in `deploy/aws/.state/` (git-ignored).

Stripe cannot call the box, since nothing is public. For webhooks during a demo, run
`stripe listen --forward-to http://stripe.jwallet.localhost:8080/<stripe-bridge webhook path>`
on your laptop with the tunnel open.

### Deploy details

`jw-aws deploy` reads the `jwallet/*` images from `kubectl kustomize deploy/k8s/overlays/k3s-aws`,
builds them for the box's platform with `deploy/k8s/scripts/build-images.sh`, streams
`docker save` over SSH into `k3s ctr images import` (no registry, no ECR storage charge),
creates the `jwallet-stripe` secret from `.env` with `deploy/k8s/scripts/secrets.sh`, then runs
`deploy/k8s/scripts/up.sh k3s-aws` (apply, wait for data stores, migrate, restart apps).

## State and safety

- OpenTofu state is local (`deploy/aws/tofu/terraform.tfstate`, git-ignored). It holds resource
  ids, not secrets. Lose it and you must delete the resources by hand (all tagged
  `Project=j-wallet`), so keep the repo checkout or back the file up.
- The AMI and user data are ignored after creation, so a newer Amazon Linux never replaces a
  box holding demo data. `destroy` then `up` rebuilds from scratch.
- Instance metadata requires IMDSv2; the root volume is encrypted; the instance role can only
  talk to Systems Manager.
- Stripe keys are sandbox keys (`sk_test_...`) only, held in a Kubernetes secret on the box.

## Tests

CI (`.github/workflows/ci-aws.yml`) runs `tofu fmt`, `tofu validate` and `tofu test`, which plans
against a mocked AWS provider and asserts the cost and safety properties above (no inbound
rules, stop-not-terminate, standard credits, gp3, spot stops on interruption, budget only with
an email). It also shellchecks `jw-aws` and the rendered user data. Nothing touches AWS.
