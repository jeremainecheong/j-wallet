# What the box needs once public_host is set: an address that survives a stop, and somewhere off
# the box to keep database backups. None of it exists for a closed box.

resource "aws_eip" "box" {
  count    = local.public ? 1 : 0
  domain   = "vpc"
  instance = aws_instance.box.id

  tags = { Name = var.name }

  lifecycle {
    precondition {
      condition     = strcontains(var.acme_email, "@")
      error_message = "Set acme_email as well as public_host."
    }
  }
}

resource "aws_s3_bucket" "backups" {
  count         = local.public ? 1 : 0
  bucket_prefix = "${var.name}-backups-"
  force_destroy = var.delete_backups_on_destroy
}

resource "aws_s3_bucket_public_access_block" "backups" {
  count                   = local.public ? 1 : 0
  bucket                  = aws_s3_bucket.backups[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# With versioning, a delete from the box only hides an object. The box may not delete versions, so
# whoever takes it over cannot destroy the backups.
resource "aws_s3_bucket_versioning" "backups" {
  count  = local.public ? 1 : 0
  bucket = aws_s3_bucket.backups[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backups" {
  count  = local.public ? 1 : 0
  bucket = aws_s3_bucket.backups[0].id

  rule {
    id     = "expire"
    status = "Enabled"
    filter {}

    expiration {
      days = var.backup_days
    }
    noncurrent_version_expiration {
      noncurrent_days = var.backup_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.backups]
}

resource "aws_iam_role_policy" "backups" {
  count = local.public ? 1 : 0
  name  = "write-backups"
  role  = aws_iam_role.box.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.backups[0].arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.backups[0].arn}/*"
      },
    ]
  })
}
