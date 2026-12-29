variable "region" {
  description = "AWS region. us-east-1 is the cheapest for t4g; prices elsewhere differ (see deploy/aws/README.md)."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Name prefix for every resource."
  type        = string
  default     = "jwallet-demo"
}

variable "instance_type" {
  description = "One box runs the whole stack. t4g.xlarge = 4 vCPU, 16 GiB, Graviton (arm64)."
  type        = string
  default     = "t4g.xlarge"
}

variable "market" {
  description = "on-demand, or spot (persistent request that stops instead of terminating when AWS reclaims it)."
  type        = string
  default     = "on-demand"

  validation {
    condition     = contains(["on-demand", "spot"], var.market)
    error_message = "market must be on-demand or spot."
  }
}

variable "cpu_credits" {
  description = "Burstable CPU credit mode. standard never bills extra but throttles to baseline under sustained load; unlimited bills surplus credits."
  type        = string
  default     = "standard"

  validation {
    condition     = contains(["standard", "unlimited"], var.cpu_credits)
    error_message = "cpu_credits must be standard or unlimited."
  }
}

variable "root_volume_gb" {
  description = "gp3 root volume. Holds the OS, k3s, container images and every database. Billed while stopped."
  type        = number
  default     = 40

  validation {
    condition     = var.root_volume_gb >= 20 && var.root_volume_gb <= 200
    error_message = "root_volume_gb must be between 20 and 200."
  }
}

variable "auto_stop_hours" {
  description = "The box powers itself off this many hours after each boot unless extended (bin/jw-aws extend). 0 disables. Default: 4, or 0 when public_host is set."
  type        = number
  default     = null

  validation {
    condition     = var.auto_stop_hours == null ? true : var.auto_stop_hours >= 0 && var.auto_stop_hours <= 24
    error_message = "auto_stop_hours must be between 0 and 24."
  }
}

variable "public_host" {
  description = "Host name to serve the app on over HTTPS, for example pay.example.com. Empty keeps the box closed to the internet. Set it before the first `up`."
  type        = string
  default     = ""

  validation {
    condition     = var.public_host == "" || can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.public_host))
    error_message = "public_host must be a lower-case host name without https:// or a path."
  }
}

variable "acme_email" {
  description = "Address Let's Encrypt may write to about the certificate. Required with public_host."
  type        = string
  default     = ""
}

variable "backup_days" {
  description = "How long database backups stay in S3 (public box only)."
  type        = number
  default     = 14
}

variable "delete_backups_on_destroy" {
  description = "Let `destroy` delete the backup bucket while it still holds backups."
  type        = bool
  default     = false
}

variable "k3s_channel" {
  description = "k3s release channel (stable, latest) or an exact version such as v1.34.2+k3s1."
  type        = string
  default     = "stable"
}

variable "budget_email" {
  description = "If set, an AWS Budget emails this address at 50%, 80% and 100% of monthly_budget_usd (actual) and 100% (forecast)."
  type        = string
  default     = ""
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget for the whole account, in USD."
  type        = number
  default     = 20
}

variable "vpc_cidr" {
  description = "CIDR of the dedicated VPC. Nothing else lives in it."
  type        = string
  default     = "10.42.0.0/16"
}
