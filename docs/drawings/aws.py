"""jwallet on one AWS server: what OpenTofu creates, and what runs inside."""

from tech import Diagram

ALT = (
    "jwallet on AWS. Visitors reach an Elastic IP through an internet gateway into a VPC with one public subnet, where a security group lets in "
    "ports 80 and 443. One EC2 Graviton server runs k3s, a small Kubernetes: Traefik with a Let's Encrypt certificate, web, edge_api, core, the workers, "
    "CockroachDB, Kafka, Redis and Temporal on an encrypted EBS disk. The person who runs it connects through Systems Manager, so SSH is not open. "
    "CockroachDB backs up to a private S3 bucket every 15 minutes, and AWS Budgets sends an email before it costs too much."
)


def draw(theme):
    d = Diagram(1290, 880, theme, ALT)
    d.group(196, 34, 1060, 780, "AWS Cloud", "aws", "aws-cloud")
    d.group(216, 80, 1020, 716, "Region", "region", "aws-region", dash="6 5")
    d.group(334, 126, 712, 652, "VPC", "vpc", "aws-vpc")
    d.group(424, 172, 604, 588, "Public subnet and security group: 80, 443", "subnet", "aws-subnet")
    d.group(530, 220, 480, 522, "EC2 Graviton (t4g), k3s", "cluster", "k3s")

    user = d.node(86, 340, None, "Visitors", ["your own", "domain"], glyph="Users")
    stripe = d.node(86, 180, "stripe", "Stripe", "signed events")
    ops = d.node(86, 640, "opentofu", "Operator", ["jw-aws up,", "deploy, rollback"])
    igw = d.node(334, 340, "aws-igw", "", size=52)
    d.text(278, 384, "Internet", 15.5, 600, "ink", "middle")
    d.text(278, 403, "gateway", 15.5, 600, "ink", "middle")
    ec2 = d.node(474, 340, "aws-ec2", "EC2", ["Elastic", "IP"], size=56)
    d.node(474, 560, "aws-ebs", "EBS", ["gp3 40 GB,", "encrypted"], size=52)

    traefik = d.node(596, 340, "traefik", "Traefik", "HTTPS")
    web = d.node(728, 296, "nextjs", "web")
    edge = d.node(728, 430, "rails", "edge_api")
    core = d.node(846, 430, "ruby", "core", rim="app")
    db = d.node(956, 430, "cockroach", "Cockroach", "changefeeds", rim="data", title_size=17)
    d.node(846, 296, "redis", "Redis")
    d.node(956, 296, "temporal", "Temporal")
    d.node(728, 570, "ruby", "workers", badge="temporal")
    d.node(846, 570, "ruby", "mail, hooks", badge="kafka", title_size=16)
    kafka = d.node(956, 570, "kafka", "Kafka")
    d.node(596, 570, "docker", "Images", ["last 3", "releases kept"])
    d.box(560, 676, 432, 46, r=8, fill="panel", rim="edge", width=1.2)
    d.text(776, 705, "Not used, to save cost: NAT, EKS, RDS, MSK, load balancer", 15.5, 500, "soft", "middle")

    s3 = d.node(1142, 430, "aws-s3", "S3", ["backups, every", "15 minutes,", "kept 14 days"], size=56)
    d.node(1142, 190, "aws-iam", "IAM role", ["SSM access, S3", "backups"], size=56)
    d.node(1142, 660, "aws-budgets", "Budgets", ["email alert before", "overspending"], size=56)
    ssm = d.node(275, 640, "aws-ssm", "Systems", ["Manager"], size=52)

    d.wire(user.R, igw.L, ink="sync", label="HTTPS", number=1, at=(196, 340))
    d.wire(stripe.R, (232, 180), (232, 328), (igw.L[0], 328), ink="outside")
    d.wire(igw.R, ec2.L, ink="sync", number=2)
    d.wire(ec2.R, traefik.L, ink="sync")
    d.wire(traefik.R, (662, 340), (662, 296), web.L, ink="sync")
    d.wire(traefik.R, (662, 340), (662, 430), edge.L, ink="sync", label="/v1", at=(662, 392))
    d.wire(web.B, edge.T, ink="sync")
    d.wire(edge.R, core.L, ink="sync", number=3)
    d.wire(core.R, db.L, ink="sync")
    d.wire(db.B, kafka.T, ink="event")
    d.wire(db.R, s3.L, ink="outside", number=4)
    d.wire(ops.R, ssm.L, ink="watch", dash="6 4", number=5)
    d.legend(216, 846, ("sync", None, "request"), ("event", None, "event"), ("outside", None, "Stripe, backups"), ("watch", "6 4", "a session, without an open SSH port"))
    return d
