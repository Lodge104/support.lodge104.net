terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
    }
  }
}

# ---------------------------------------------------------------------------
# Bucket. Prod adopts the existing Lightsail-era bucket
# (lodge104-osticket-attachments) with `terragrunt import` -- see
# docs/migration-lightsail.md -- so the 318 existing objects keep their keys
# and the storage-s3 plugin config in the DB stays valid.
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "this" {
  bucket        = var.bucket_name
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "noncurrent-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_expiration_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "bucket" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.bucket.json

  depends_on = [aws_s3_bucket_public_access_block.this]
}

# ---------------------------------------------------------------------------
# IAM user for the storage-s3 plugin. The plugin only supports static access
# keys (no instance-profile credentials), so this is the one long-lived key in
# the stack; it is scoped to this bucket and stored in Secrets Manager.
# ---------------------------------------------------------------------------
resource "aws_iam_user" "plugin" {
  name = var.iam_user_name
  path = "/osticket/"
}

data "aws_iam_policy_document" "plugin" {
  statement {
    sid       = "Bucket"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [aws_s3_bucket.this.arn]
  }

  statement {
    sid = "Objects"
    # The plugin's uploader sends x-amz-acl (default "private") and uses
    # multipart uploads for large files.
    actions   = ["s3:GetObject", "s3:PutObject", "s3:PutObjectAcl", "s3:DeleteObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"]
    resources = ["${aws_s3_bucket.this.arn}/*"]
  }
}

resource "aws_iam_user_policy" "plugin" {
  name   = "${var.iam_user_name}-bucket"
  user   = aws_iam_user.plugin.name
  policy = data.aws_iam_policy_document.plugin.json
}

resource "aws_iam_access_key" "plugin" {
  user = aws_iam_user.plugin.name
}

resource "aws_secretsmanager_secret" "plugin" {
  name                    = var.secret_name
  description             = "Access key for the osTicket storage-s3 plugin (bucket ${var.bucket_name})."
  recovery_window_in_days = var.secret_recovery_window_in_days
}

resource "aws_secretsmanager_secret_version" "plugin" {
  secret_id = aws_secretsmanager_secret.plugin.id
  secret_string = jsonencode({
    bucket            = aws_s3_bucket.this.id
    region            = aws_s3_bucket.this.region
    access_key_id     = aws_iam_access_key.plugin.id
    secret_access_key = aws_iam_access_key.plugin.secret
  })
}
