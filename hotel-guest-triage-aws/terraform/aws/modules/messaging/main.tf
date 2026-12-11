# Messaging layer
# 1. Main SQS queue: absorbs the check-in spike. Messages wait here safely
#    until a worker is free, instead of being dropped.
# 2. Dead letter queue (DLQ): a message that fails max_receive_count times lands here,
#    so it is never silently lost. An alarm fires on any message in the DLQ.
# 3. Staff SNS topic: emails staff when a ticket is created.
# 4. Alarms SNS topic: emails you when a CloudWatch alarm fires.

resource "aws_sqs_queue" "dlq" {
  name                              = "${var.name_prefix}-messages-dlq"
  message_retention_seconds         = 1209600 # 14 days, the maximum, to give you time to investigate
  kms_master_key_id                 = var.kms_key_arn
  kms_data_key_reuse_period_seconds = 300
}

resource "aws_sqs_queue" "main" {
  name = "${var.name_prefix}-messages"

  # Must be LONGER than the worker Lambda timeout. If it is shorter, a message becomes
  # visible again while still being processed, and the guest gets two replies.
  # AWS recommends at least 6 times the function timeout.
  visibility_timeout_seconds = var.visibility_timeout_seconds

  message_retention_seconds         = 86400 # 1 day. A guest message older than this is useless.
  kms_master_key_id                 = var.kms_key_arn
  kms_data_key_reuse_period_seconds = 300

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })
}

# Only our main queue is allowed to send failed messages to the DLQ.
resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.main.arn]
  })
}

resource "aws_sns_topic" "staff" {
  name              = "${var.name_prefix}-staff-alerts"
  kms_master_key_id = var.kms_key_arn
}

# You must click the confirmation link AWS emails you, or no alerts arrive.
resource "aws_sns_topic_subscription" "staff_email" {
  topic_arn = aws_sns_topic.staff.arn
  protocol  = "email"
  endpoint  = var.staff_email
}

resource "aws_sns_topic" "alarms" {
  name              = "${var.name_prefix}-ops-alarms"
  kms_master_key_id = var.kms_key_arn
}

resource "aws_sns_topic_subscription" "alarm_email" {
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}
