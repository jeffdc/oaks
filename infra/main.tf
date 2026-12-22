# Oaks infrastructure on AWS. Resources made by hand before OpenTofu managed
# them were brought in with `tofu import`. Fly is not managed here:
# the app is configured by fly.toml and its secrets by `fly secrets`.
#
# The V1 app (oak-compendium-api) is NOT managed here; do not modify it.

# -----------------------------------------------------------------------------
# AWS — S3 bucket for Litestream backups
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "litestream_backups" {
  bucket = var.s3_bucket_name
}

# Versioned so the server's own key can't destroy the backups: Litestream's
# key may delete objects, which only hides them behind a delete marker, but not
# object versions (no s3:DeleteObjectVersion below). A server that was taken
# over could delete the database and its backups together otherwise. Once on,
# versioning can only be suspended, never turned off.
resource "aws_s3_bucket_versioning" "litestream_backups" {
  bucket = aws_s3_bucket.litestream_backups.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "litestream_backups" {
  bucket = aws_s3_bucket.litestream_backups.id

  # Versioning must be on before noncurrent-version rules mean anything.
  depends_on = [aws_s3_bucket_versioning.litestream_backups]

  rule {
    id     = "expire-old-generations"
    status = "Enabled"

    # Litestream manages its own generations; clean up anything older than 30 days
    expiration {
      days = 30
    }
  }

  # What Litestream deletes as it retires old snapshots and WAL segments stays
  # recoverable for 30 days, then goes.
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }

  rule {
    id     = "remove-expired-delete-markers"
    status = "Enabled"

    filter {}

    expiration {
      expired_object_delete_marker = true
    }
  }
}

resource "aws_s3_bucket_public_access_block" "litestream_backups" {
  bucket = aws_s3_bucket.litestream_backups.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -----------------------------------------------------------------------------
# AWS — IAM user + policy for Litestream
# -----------------------------------------------------------------------------

resource "aws_iam_user" "litestream" {
  name = "litestream-oaks"

  tags = {
    Project = "oaks"
    Purpose = "litestream-s3-replication"
  }
}

resource "aws_iam_policy" "litestream_backup" {
  name        = "LitestreamOaksBackup"
  description = "Allows Litestream to replicate SQLite WAL to S3"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "LitestreamBackups"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
        ]
        Resource = [
          aws_s3_bucket.litestream_backups.arn,
          "${aws_s3_bucket.litestream_backups.arn}/*",
        ]
      }
    ]
  })
}

resource "aws_iam_user_policy_attachment" "litestream" {
  user       = aws_iam_user.litestream.name
  policy_arn = aws_iam_policy.litestream_backup.arn
}

resource "aws_iam_access_key" "litestream" {
  user = aws_iam_user.litestream.name
}
