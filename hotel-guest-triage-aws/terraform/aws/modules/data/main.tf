# Data layer
# messages table: one row per guest message. Holds status and the reply,
#                 but NOT the guest's message text (that only lives in SQS for up to 1 day).
#                 Rows expire automatically after message_ttl_days (data retention).
# tickets table:  one row per staff handoff. A GSI on status lets staff list open tickets fast.
# FAQ bucket:     private S3 bucket holding the hotel FAQ the agent is allowed to answer from.

data "aws_caller_identity" "current" {}

resource "aws_dynamodb_table" "messages" {
  name         = "${var.name_prefix}-messages"
  billing_mode = "PAY_PER_REQUEST" # no capacity planning; scales with the spike
  hash_key     = "request_id"

  attribute {
    name = "request_id"
    type = "S"
  }

  # DynamoDB deletes rows after this Unix timestamp. Less stored personal data = less risk.
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = var.kms_key_arn
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_dynamodb_table" "tickets" {
  name         = "${var.name_prefix}-tickets"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "ticket_id"

  attribute {
    name = "ticket_id"
    type = "S"
  }

  attribute {
    name = "status"
    type = "S"
  }

  attribute {
    name = "created_at"
    type = "N"
  }

  # Lets the staff CLI ask "give me all open tickets, oldest first" without a full table scan.
  global_secondary_index {
    name            = "status-index"
    hash_key        = "status"
    range_key       = "created_at"
    projection_type = "ALL"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = var.kms_key_arn
  }

  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_s3_bucket" "faq" {
  bucket = "${var.name_prefix}-faq-${data.aws_caller_identity.current.account_id}"

  # Learning setting: lets terraform destroy remove the bucket even though it has objects.
  # In production you would set this to false.
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "faq" {
  bucket                  = aws_s3_bucket.faq.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "faq" {
  bucket = aws_s3_bucket.faq.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "faq" {
  bucket = aws_s3_bucket.faq.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

data "aws_iam_policy_document" "faq" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.faq.arn, "${aws_s3_bucket.faq.arn}/*"]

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

resource "aws_s3_bucket_policy" "faq" {
  bucket = aws_s3_bucket.faq.id
  policy = data.aws_iam_policy_document.faq.json

  depends_on = [aws_s3_bucket_public_access_block.faq]
}

# Uploads knowledge-base/hotel-faq.md. Edit the file and re-apply to update the FAQ.
resource "aws_s3_object" "faq" {
  bucket       = aws_s3_bucket.faq.id
  key          = "hotel-faq.md"
  source       = var.faq_file_path
  source_hash  = filemd5(var.faq_file_path)
  content_type = "text/markdown"

  depends_on = [aws_s3_bucket_server_side_encryption_configuration.faq]
}
