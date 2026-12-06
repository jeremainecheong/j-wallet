terraform {
  # OpenTofu 1.8+ (or Terraform 1.7+). State stays local in this folder: one person, one box.
  required_version = ">= 1.8.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "j-wallet"
      Component = "demo-box"
      ManagedBy = "opentofu"
    }
  }
}
