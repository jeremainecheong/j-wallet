output "instance_id" {
  description = "Used by bin/jw-aws for start, stop and the SSM tunnel."
  value       = aws_instance.box.id
}

output "region" {
  value = var.region
}

output "architecture" {
  description = "Container images must be built for this platform."
  value       = "linux/${local.k8s_arch}"
}

output "availability_zone" {
  value = local.az
}

output "market" {
  value = var.market
}
