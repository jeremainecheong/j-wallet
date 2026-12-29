# One EC2 instance running k3s with the whole J-Wallet stack, for demos. Stopped when idle.
#
# Cost shape (details in ../README.md): the instance and its public IPv4 bill only while running;
# the gp3 root volume bills all the time until `destroy`. No NAT gateway, no load balancer,
# no EKS/RDS/MSK, no inbound ports: access is SSH tunnelled through SSM. Setting public_host adds
# an Elastic IP, ports 80 and 443, and a bucket for database backups (public.tf).

locals {
  arch      = contains(data.aws_ec2_instance_type.this.supported_architectures, "arm64") ? "arm64" : "x86_64"
  k8s_arch  = local.arch == "arm64" ? "arm64" : "amd64"
  az        = sort(data.aws_ec2_instance_type_offerings.this.locations)[0]
  is_spot   = var.market == "spot"
  public    = var.public_host != ""
  auto_stop = coalesce(var.auto_stop_hours, local.public ? 0 : 4)
  ami_param = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${local.arch}"
}

data "aws_ec2_instance_type" "this" {
  instance_type = var.instance_type
}

# Not every AZ offers every type; pick the first that does.
data "aws_ec2_instance_type_offerings" "this" {
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [var.instance_type]
  }
}

# Latest Amazon Linux 2023 for the instance's architecture. It ships the SSM agent and
# EC2 Instance Connect, which is all the access path needs.
data "aws_ssm_parameter" "ami" {
  name = local.ami_param
}

# --- Network: a public subnet with an internet gateway. Free; only the public IPv4 bills. ---

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = var.name }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.this.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 0)
  availability_zone       = local.az
  map_public_ip_on_launch = true

  tags = { Name = "${var.name}-public" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = { Name = "${var.name}-public" }
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

# No ingress rules at all, unless the box is public: then http and https only. Egress is open so the box can reach SSM, image registries and Stripe.
resource "aws_security_group" "box" {
  name        = var.name
  description = "J-Wallet demo box: no inbound, all outbound"
  vpc_id      = aws_vpc.this.id

  # An explicit empty list, so that clearing public_host closes the ports again.
  ingress = [for port in local.public ? [80, 443] : [] : {
    description      = port == 80 ? "http, redirected to https" : "https"
    from_port        = port
    to_port          = port
    protocol         = "tcp"
    cidr_blocks      = ["0.0.0.0/0"]
    ipv6_cidr_blocks = []
    prefix_list_ids  = []
    security_groups  = []
    self             = false
  }]

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = var.name }
}

# --- IAM: the instance may only register with Systems Manager. ---

data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "box" {
  name               = var.name
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.box.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "box" {
  name = var.name
  role = aws_iam_role.box.name
}

# --- The box. ---

resource "aws_instance" "box" {
  ami                    = data.aws_ssm_parameter.ami.insecure_value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.box.id]
  iam_instance_profile   = aws_iam_instance_profile.box.name

  # `shutdown -h` from the auto-stop timer stops (not terminates) the instance.
  instance_initiated_shutdown_behavior = "stop"

  user_data = templatefile("${path.module}/user-data.sh.tftpl", {
    k3s_channel     = var.k3s_channel
    auto_stop_hours = local.auto_stop
  })

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_gb
    encrypted             = true
    delete_on_termination = true
  }

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  dynamic "credit_specification" {
    for_each = data.aws_ec2_instance_type.this.burstable_performance_supported ? [1] : []
    content {
      cpu_credits = var.cpu_credits
    }
  }

  dynamic "instance_market_options" {
    for_each = local.is_spot ? [1] : []
    content {
      market_type = "spot"
      spot_options {
        spot_instance_type             = "persistent"
        instance_interruption_behavior = "stop"
      }
    }
  }

  tags = { Name = var.name }

  lifecycle {
    # A newer AMI or edited user data must not replace a box holding demo data.
    # Run `bin/jw-aws destroy && bin/jw-aws up` to rebuild deliberately.
    ignore_changes = [ami, user_data]
  }
}

# --- Optional budget alert. Budgets without actions are free. ---

resource "aws_budgets_budget" "monthly" {
  count = var.budget_email == "" ? 0 : 1

  name         = "${var.name}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = [50, 80, 100]
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      notification_type          = "ACTUAL"
      subscriber_email_addresses = [var.budget_email]
    }
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}
