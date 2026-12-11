variable "create_trail" {
  type    = bool
  default = false
}

locals {
  trail_name = "${var.prefix}-organization"
  trail_arn  = "arn:aws:cloudtrail:${var.region}:${var.management_account_id}:trail/${local.trail_name}"
  archive    = "${var.prefix}-audit-${var.management_account_id}-${var.region}"
  bucket_arn = "arn:aws:s3:::${local.archive}"
  service    = { Service = "cloudtrail.amazonaws.com" }
  source     = { "aws:SourceArn" = local.trail_arn }
}

resource "aws_s3_bucket" "archive" {
  count         = var.create_trail ? 1 : 0
  bucket        = local.archive
  force_destroy = false
}

resource "aws_s3_bucket_public_access_block" "archive" {
  count                   = var.create_trail ? 1 : 0
  bucket                  = aws_s3_bucket.archive[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "archive" {
  count  = var.create_trail ? 1 : 0
  bucket = aws_s3_bucket.archive[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_policy" "archive" {
  count  = var.create_trail ? 1 : 0
  bucket = aws_s3_bucket.archive[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [local.bucket_arn, "${local.bucket_arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
      {
        Effect    = "Allow"
        Principal = local.service
        Action    = "s3:GetBucketAcl"
        Resource  = local.bucket_arn
        Condition = { StringEquals = local.source }
      },
      {
        Effect    = "Allow"
        Principal = local.service
        Action    = "s3:PutObject"
        Resource  = [for path in [var.management_account_id, data.aws_organizations_organization.current.id] : "${local.bucket_arn}/AWSLogs/${path}/*"]
        Condition = { StringEquals = merge(local.source, { "s3:x-amz-acl" = "bucket-owner-full-control" }) }
      }
    ]
  })
}

resource "aws_kms_key" "audit" {
  count                   = var.create_trail ? 1 : 0
  enable_key_rotation     = true
  deletion_window_in_days = 30
  lifecycle {
    prevent_destroy = true
  }
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.management_account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Effect    = "Allow"
        Principal = local.service
        Action    = "kms:GenerateDataKey*"
        Resource  = "*"
        Condition = {
          StringEquals = local.source
          StringLike   = { "kms:EncryptionContext:aws:cloudtrail:arn" = "arn:aws:cloudtrail:*:*:trail/${local.trail_name}" }
        }
      },
      {
        Effect    = "Allow"
        Principal = local.service
        Action    = "kms:DescribeKey"
        Resource  = "*"
      }
    ]
  })
}

resource "aws_cloudtrail" "organization" {
  count                         = var.create_trail ? 1 : 0
  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.archive[0].id
  kms_key_id                    = aws_kms_key.audit[0].arn
  is_organization_trail         = true
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_logging                = true
  enable_log_file_validation    = true
  depends_on                    = [aws_s3_bucket_policy.archive, aws_s3_bucket_public_access_block.archive, aws_s3_bucket_versioning.archive]
}

output "trail_arn" {
  value = one(aws_cloudtrail.organization[*].arn)
}
