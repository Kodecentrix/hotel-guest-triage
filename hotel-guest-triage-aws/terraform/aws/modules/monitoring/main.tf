# Monitoring: one dashboard laid out by layer, alarms on leading signals, and a budget.
#   1 Guest experience   2 Routing quality   3 Handoff quality
#   4 Bedrock            5 Queue             6 Containers and load balancer
# Custom metrics (namespace var.metric_namespace) come from the app via Embedded Metric Format.

data "aws_region" "current" {}

locals {
  region = data.aws_region.current.region
  ns     = var.metric_namespace
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = var.name_prefix

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "1. Guest: time to first response (ms)"
          region = local.region, view = "timeSeries", period = 60
          metrics = [
            [local.ns, "TimeToFirstResponseMs", "Service", "worker", { stat = "p50", label = "p50" }],
            [local.ns, "TimeToFirstResponseMs", "Service", "worker", { stat = "p95", label = "p95" }],
            [local.ns, "TimeToFirstResponseMs", "Service", "worker", { stat = "p99", label = "p99" }],
          ]
          annotations = { horizontal = [{ value = var.response_slo_ms, label = "SLO" }] }
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "2. Routing: answered, escalated, AI fallbacks, guardrail blocks"
          region = local.region, view = "timeSeries", stat = "Sum", period = 60
          metrics = [
            [local.ns, "FaqAnswered", "Service", "worker"],
            [local.ns, "Escalations", "Service", "worker"],
            [local.ns, "AIFallbacks", "Service", "worker"],
            [local.ns, "GuardrailBlocks", "Service", "worker"],
            [local.ns, "AIFailovers", "Service", "worker", { label = "Failovers to backup model" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title  = "3. Handoff: completeness (1 = all fields) and staff pickup p95 (ms)"
          region = local.region, view = "timeSeries", period = 300
          metrics = [
            [local.ns, "HandoffComplete", "Service", "worker", { stat = "Average", label = "Completeness" }],
            [local.ns, "StaffPickupTimeMs", "Service", "staff", { stat = "p95", label = "Pickup p95", yAxis = "right" }],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 6, width = 12, height = 6
        properties = {
          title  = "4. Bedrock: latency and throttles"
          region = local.region, view = "timeSeries", period = 60
          metrics = [
            ["AWS/Bedrock", "TimeToFirstToken", "ModelId", var.model_id, { stat = "p95", label = "TTFT p95" }],
            ["AWS/Bedrock", "InvocationLatency", "ModelId", var.model_id, { stat = "p95", label = "Latency p95" }],
            ["AWS/Bedrock", "InvocationThrottles", "ModelId", var.model_id, { stat = "Sum", label = "Throttles", yAxis = "right" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 12, width = 12, height = 6
        properties = {
          title  = "5. Queue: oldest message age (s), backlog and DLQ"
          region = local.region, view = "timeSeries", period = 60
          metrics = [
            ["AWS/SQS", "ApproximateAgeOfOldestMessage", "QueueName", var.queue_name, { stat = "Maximum", label = "Oldest message age" }],
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.queue_name, { stat = "Maximum", label = "Backlog", yAxis = "right" }],
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.dlq_name, { stat = "Maximum", label = "DLQ", yAxis = "right" }],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 12, width = 12, height = 6
        properties = {
          title  = "6. Containers: running tasks and CPU"
          region = local.region, view = "timeSeries", period = 60
          metrics = [
            ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.cluster_name, "ServiceName", var.worker_service_name, { stat = "Average", label = "Worker tasks" }],
            ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.cluster_name, "ServiceName", var.api_service_name, { stat = "Average", label = "API tasks" }],
            ["AWS/ECS", "CPUUtilization", "ClusterName", var.cluster_name, "ServiceName", var.worker_service_name, { stat = "Average", label = "Worker CPU %", yAxis = "right" }],
            ["AWS/ECS", "CPUUtilization", "ClusterName", var.cluster_name, "ServiceName", var.api_service_name, { stat = "Average", label = "API CPU %", yAxis = "right" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 18, width = 24, height = 6
        properties = {
          title  = "7. Load balancer: requests, latency, errors"
          region = local.region, view = "timeSeries", period = 60
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum", label = "Requests" }],
            ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p95", label = "Target p95 (s)", yAxis = "right" }],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum", label = "Target 5xx" }],
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", var.alb_arn_suffix, { stat = "Sum", label = "ALB 5xx" }],
          ]
        }
      },
    ]
  })
}

# ---------------------------------------------------------------- alarms

resource "aws_cloudwatch_metric_alarm" "queue_age" {
  alarm_name          = "${var.name_prefix}-queue-age-high"
  alarm_description   = "Guest messages are waiting more than 30 seconds before a worker picks them up."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  dimensions          = { QueueName = var.queue_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 30
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "dlq_not_empty" {
  alarm_name          = "${var.name_prefix}-dlq-not-empty"
  alarm_description   = "At least one guest message failed all retries."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = var.dlq_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "slow_response" {
  alarm_name          = "${var.name_prefix}-p95-response-slow"
  alarm_description   = "p95 time to first response is above the SLO for 5 minutes."
  namespace           = local.ns
  metric_name         = "TimeToFirstResponseMs"
  dimensions          = { Service = "worker" }
  extended_statistic  = "p95"
  period              = 60
  evaluation_periods  = 5
  threshold           = var.response_slo_ms
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "bedrock_throttles" {
  alarm_name          = "${var.name_prefix}-bedrock-throttles"
  alarm_description   = "Bedrock is throttling calls. You may be hitting your tokens per minute quota."
  namespace           = "AWS/Bedrock"
  metric_name         = "InvocationThrottles"
  dimensions          = { ModelId = var.model_id }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "worker_errors" {
  alarm_name          = "${var.name_prefix}-worker-processing-errors"
  alarm_description   = "The worker is failing to process messages. They will retry, then land in the DLQ."
  namespace           = local.ns
  metric_name         = "ProcessingErrors"
  dimensions          = { Service = "worker" }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "ai_fallbacks" {
  alarm_name          = "${var.name_prefix}-ai-fallbacks"
  alarm_description   = "More than 5 messages in 5 minutes fell back to staff because the AI layer failed."
  namespace           = local.ns
  metric_name         = "AIFallbacks"
  dimensions          = { Service = "worker" }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
}

resource "aws_cloudwatch_metric_alarm" "api_no_running_tasks" {
  alarm_name          = "${var.name_prefix}-api-down"
  alarm_description   = "No API task is running. Guests cannot send messages."
  namespace           = "ECS/ContainerInsights"
  metric_name         = "RunningTaskCount"
  dimensions          = { ClusterName = var.cluster_name, ServiceName = var.api_service_name }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching" # no data from a running service is itself a bad sign
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

# The primary model is failing and the backup model is carrying the load. Guests are fine,
# but you have lost your safety margin. Find out why before the backup is throttled too.
resource "aws_cloudwatch_metric_alarm" "ai_failovers" {
  alarm_name          = "${var.name_prefix}-ai-failover-to-backup-model"
  alarm_description   = "Worker is failing over to the backup Bedrock model. Check throttles, quotas and IAM."
  namespace           = local.ns
  metric_name         = "AIFailovers"
  dimensions          = { Service = "worker" }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

# A backup that silently stops is worse than no backup: you only find out when you need it.
# Missing data counts as breaching, so "no successful backup in 26 hours" fires the alarm.
resource "aws_cloudwatch_metric_alarm" "backup_missing" {
  count = var.backup_enabled ? 1 : 0

  alarm_name          = "${var.name_prefix}-offsite-backup-missing"
  alarm_description   = "No successful backup to Oracle Cloud in the last 26 hours."
  namespace           = local.ns
  metric_name         = "BackupSucceeded"
  dimensions          = { Service = "backup" }
  statistic           = "Sum"
  period              = 3600
  evaluation_periods  = 26
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [var.alarm_topic_arn]
  ok_actions          = [var.alarm_topic_arn]
}

# ---------------------------------------------------------------- cost guard
# Budgets cover the whole AWS account. Create it in one environment only (prod sets create_budget = false).

resource "aws_budgets_budget" "monthly" {
  count = var.create_budget ? 1 : 0

  name         = "${var.project}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 50
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}
