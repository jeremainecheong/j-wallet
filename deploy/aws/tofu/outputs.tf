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

output "public_host" {
  description = "Empty when the box is closed."
  value       = var.public_host
}

output "public_ip" {
  description = "Point public_host's A record here."
  value       = local.public ? aws_eip.box[0].public_ip : ""
}

output "acme_email" {
  value = var.acme_email
}

output "backup_uri" {
  description = "Where CockroachDB writes backups, using the instance role."
  value       = local.public ? "s3://${aws_s3_bucket.backups[0].bucket}/cockroach?AUTH=implicit&AWS_REGION=${var.region}" : ""
}
