# Offline tests: `tofu test` plans against a mocked AWS provider, so no credentials are
# needed and nothing is created. CI runs these on every change to deploy/aws.

mock_provider "aws" {
  mock_data "aws_ec2_instance_type" {
    defaults = {
      supported_architectures         = ["arm64"]
      burstable_performance_supported = true
    }
  }

  mock_data "aws_ec2_instance_type_offerings" {
    defaults = {
      locations = ["us-east-1b", "us-east-1a"]
    }
  }

  mock_data "aws_ssm_parameter" {
    defaults = {
      insecure_value = "ami-0123456789abcdef0"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "defaults_are_cheap_and_closed" {
  command = plan

  assert {
    condition     = aws_instance.box.instance_type == "t4g.xlarge"
    error_message = "default instance type changed"
  }

  assert {
    condition     = output.architecture == "linux/arm64"
    error_message = "t4g must build arm64 images"
  }

  assert {
    condition     = local.ami_param == "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-arm64"
    error_message = "AMI must match the instance architecture"
  }

  assert {
    condition     = output.availability_zone == "us-east-1a"
    error_message = "AZ choice must be deterministic"
  }

  assert {
    condition     = length(aws_security_group.box.ingress) == 0
    error_message = "the box must have no inbound rules; access goes through SSM"
  }

  assert {
    condition     = aws_instance.box.instance_initiated_shutdown_behavior == "stop"
    error_message = "auto-stop must stop, never terminate"
  }

  assert {
    condition     = aws_instance.box.credit_specification[0].cpu_credits == "standard"
    error_message = "standard credits avoid surprise surplus-credit charges"
  }

  assert {
    condition     = length(aws_instance.box.instance_market_options) == 0
    error_message = "on-demand by default"
  }

  assert {
    condition     = aws_instance.box.root_block_device[0].volume_type == "gp3" && aws_instance.box.root_block_device[0].volume_size == 40
    error_message = "root volume must be 40 GB gp3"
  }

  assert {
    condition     = aws_instance.box.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 only"
  }

  assert {
    condition     = strcontains(aws_instance.box.user_data, "AUTO_STOP_HOURS=4") && strcontains(aws_instance.box.user_data, "INSTALL_K3S_CHANNEL")
    error_message = "user data must install k3s and arm auto-stop"
  }

  assert {
    condition     = length(aws_budgets_budget.monthly) == 0
    error_message = "no budget without an email"
  }
}

run "spot_with_budget" {
  command = plan

  variables {
    market       = "spot"
    budget_email = "alerts@example.com"
    k3s_channel  = "v1.34.2+k3s1"
  }

  assert {
    condition     = aws_instance.box.instance_market_options[0].spot_options[0].instance_interruption_behavior == "stop"
    error_message = "spot must stop on interruption so data survives"
  }

  assert {
    condition     = aws_instance.box.instance_market_options[0].spot_options[0].spot_instance_type == "persistent"
    error_message = "stop-on-interruption needs a persistent request"
  }

  assert {
    condition     = length(aws_budgets_budget.monthly) == 1 && aws_budgets_budget.monthly[0].limit_amount == "20"
    error_message = "budget must be created when an email is given"
  }

  assert {
    condition     = strcontains(aws_instance.box.user_data, "K3S_RELEASE=\"v1.34.2+k3s1\"")
    error_message = "an exact k3s version must be passed through"
  }
}

run "x86_instance_uses_amd64" {
  command = plan

  variables {
    instance_type = "m7i-flex.large"
  }

  override_data {
    target = data.aws_ec2_instance_type.this
    values = {
      supported_architectures         = ["x86_64", "i386"]
      burstable_performance_supported = false
    }
  }

  assert {
    condition     = output.architecture == "linux/amd64"
    error_message = "x86 instances need amd64 images"
  }

  assert {
    condition     = length(aws_instance.box.credit_specification) == 0
    error_message = "non-burstable types take no credit specification"
  }
}

run "auto_stop_can_be_disabled" {
  command = plan

  variables {
    auto_stop_hours = 0
  }

  assert {
    condition     = strcontains(aws_instance.box.user_data, "AUTO_STOP_HOURS=0")
    error_message = "auto-stop must be switchable off"
  }
}

run "closed_box_has_no_public_parts" {
  command = plan

  assert {
    condition     = length(aws_eip.box) == 0 && length(aws_s3_bucket.backups) == 0 && length(aws_iam_role_policy.backups) == 0
    error_message = "a closed box must not pay for an address or a bucket"
  }
}

run "public_box" {
  command = apply

  variables {
    public_host = "pay.example.com"
    acme_email  = "ops@example.com"
  }

  assert {
    condition     = toset([for r in aws_security_group.box.ingress : r.from_port]) == toset([80, 443])
    error_message = "a public box opens http and https and nothing else"
  }

  assert {
    condition     = strcontains(aws_instance.box.user_data, "AUTO_STOP_HOURS=0")
    error_message = "a public box must not switch itself off"
  }

  assert {
    condition     = length(aws_eip.box) == 1
    error_message = "a public box needs an address that survives a stop"
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.backups[0].block_public_acls,
      aws_s3_bucket_public_access_block.backups[0].block_public_policy,
      aws_s3_bucket_public_access_block.backups[0].ignore_public_acls,
      aws_s3_bucket_public_access_block.backups[0].restrict_public_buckets,
    ])
    error_message = "backups must never be public"
  }

  assert {
    condition     = !strcontains(aws_iam_role_policy.backups[0].policy, "DeleteObjectVersion") && !strcontains(aws_iam_role_policy.backups[0].policy, "s3:*")
    error_message = "the box must not be able to destroy backups for good"
  }

  assert {
    condition     = startswith(output.backup_uri, "s3://") && endswith(output.backup_uri, "/cockroach?AUTH=implicit&AWS_REGION=us-east-1")
    error_message = "backup URI must use the instance role and the bucket's region"
  }
}

run "public_needs_an_email" {
  command = plan

  variables {
    public_host = "pay.example.com"
  }

  expect_failures = [aws_eip.box]
}

run "rejects_a_url_as_host" {
  command = plan

  variables {
    public_host = "https://pay.example.com"
  }

  expect_failures = [var.public_host]
}

run "rejects_unknown_market" {
  command = plan

  variables {
    market = "reserved"
  }

  expect_failures = [var.market]
}
