# ECS cluster, task definitions and the two services.
#
#   api service     behind the ALB, BLUE_GREEN deployments with automatic rollback
#   worker service  no load balancer, ROLLING deployments with automatic rollback
#
# Both run the SAME image. Only the command differs.

resource "aws_ecs_cluster" "main" {
  name = var.name_prefix

  # Container Insights: per task CPU, memory and running task counts in CloudWatch.
  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_cloudwatch_log_group" "app" {
  for_each = toset(["api", "worker"])

  name              = "/ecs/${var.name_prefix}/${each.key}"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

locals {
  # Settings both containers share. Values only, never secrets.
  shared_env = [
    { name = "AWS_REGION", value = local.region },
    { name = "METRIC_NAMESPACE", value = var.metric_namespace },
    { name = "MESSAGES_TABLE", value = var.messages_table_name },
    { name = "TICKETS_TABLE", value = var.tickets_table_name },
    { name = "QUEUE_URL", value = var.queue_url },
    { name = "MESSAGE_TTL_DAYS", value = tostring(var.message_ttl_days) },
  ]

  worker_env = [
    { name = "SERVICE_NAME", value = "worker" },
    { name = "STAFF_TOPIC_ARN", value = var.staff_topic_arn },
    { name = "MODEL_ID", value = var.model_id },
    { name = "GUARDRAIL_ID", value = var.guardrail_id },
    { name = "GUARDRAIL_VERSION", value = var.guardrail_version },
    { name = "FAQ_BUCKET", value = var.faq_bucket_name },
    { name = "FAQ_KEY", value = var.faq_object_key },
    { name = "CONFIDENCE_THRESHOLD", value = tostring(var.confidence_threshold) },
    { name = "WORKER_THREADS", value = tostring(var.worker_threads) },
    # Backup Bedrock model used when the primary is throttled or failing. Empty = off.
    { name = "FALLBACK_MODEL_ID", value = var.fallback_model_id },
  ]

  # Read only root filesystem: an attacker who gets code execution cannot write
  # tools into the container. /tmp is a separate writable scratch volume.
  hardening = {
    readonlyRootFilesystem = true
    mountPoints            = [{ sourceVolume = "tmp", containerPath = "/tmp", readOnly = false }]
    linuxParameters        = { initProcessEnabled = true } # forwards SIGTERM properly
  }
}

resource "aws_ecs_task_definition" "api" {
  family                   = "${var.name_prefix}-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.api_cpu
  memory                   = var.api_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.api_task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64" # Graviton: cheaper per vCPU hour. The image is built for arm64.
  }

  volume {
    name = "tmp"
  }

  container_definitions = jsonencode([
    merge(local.hardening, {
      name         = "api"
      image        = var.image
      essential    = true
      portMappings = [{ containerPort = 8000, protocol = "tcp" }]
      environment  = concat(local.shared_env, [{ name = "SERVICE_NAME", value = "api" }])

      healthCheck = {
        command     = ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:8000/health', timeout=3)"]
        interval    = 15
        timeout     = 5
        retries     = 3
        startPeriod = 10
      }

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.app["api"].name
          awslogs-region        = local.region
          awslogs-stream-prefix = "api"
        }
      }
    })
  ])
}

resource "aws_ecs_task_definition" "worker" {
  family                   = "${var.name_prefix}-worker"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.worker_cpu
  memory                   = var.worker_memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.worker_task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  volume {
    name = "tmp"
  }

  container_definitions = jsonencode([
    merge(local.hardening, {
      name        = "worker"
      image       = var.image
      essential   = true
      command     = ["python", "-m", "triage.worker"]
      environment = concat(local.shared_env, local.worker_env)
      stopTimeout = 30 # seconds between SIGTERM and SIGKILL: enough to finish a 20 s long poll

      # The worker touches /tmp/heartbeat on every loop. A stuck worker stops touching it,
      # fails this check, and ECS replaces the task.
      healthCheck = {
        command     = ["CMD", "python", "-c", "import os, sys, time; sys.exit(0 if time.time() - os.path.getmtime('/tmp/heartbeat') < 90 else 1)"]
        interval    = 30
        timeout     = 5
        retries     = 3
        startPeriod = 30
      }

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.app["worker"].name
          awslogs-region        = local.region
          awslogs-stream-prefix = "worker"
        }
      }
    })
  ])
}

# ---------------------------------------------------------------- services

resource "aws_ecs_service" "api" {
  name                              = "${var.name_prefix}-api"
  cluster                           = aws_ecs_cluster.main.id
  task_definition                   = aws_ecs_task_definition.api.arn
  desired_count                     = var.api_min_tasks
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 30
  enable_execute_command            = false # no shell access into production containers
  propagate_tags                    = "SERVICE"

  # Terraform waits until the deployment finishes. If ECS rolls back, apply FAILS,
  # so the pipeline stops and never promotes a bad build to production.
  wait_for_steady_state = true

  network_configuration {
    subnets          = var.task_subnet_ids
    security_groups  = [aws_security_group.api_tasks.id]
    assign_public_ip = var.assign_public_ip
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.api["blue"].arn
    container_name   = "api"
    container_port   = 8000

    advanced_configuration {
      alternate_target_group_arn = aws_lb_target_group.api["green"].arn
      production_listener_rule   = aws_lb_listener_rule.production.arn
      role_arn                   = aws_iam_role.ecs_infrastructure.arn
    }
  }

  # Blue/green: start the new version beside the old one, shift traffic,
  # keep both running for the bake time, then remove the old one.
  deployment_configuration {
    strategy             = "BLUE_GREEN"
    bake_time_in_minutes = var.bake_time_minutes
  }

  # Roll back automatically if new tasks keep failing to start...
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # ...or if the API starts returning errors after the switch.
  deployment_alarms {
    alarm_names = [aws_cloudwatch_metric_alarm.api_5xx.alarm_name]
    enable      = true
    rollback    = true
  }

  lifecycle {
    # desired_count is owned by auto scaling. load_balancer can be swapped by ECS
    # between blue and green after a deployment, so Terraform must not fight it.
    ignore_changes = [desired_count, load_balancer]
  }

  depends_on = [aws_iam_role_policy_attachment.ecs_infrastructure, aws_lb_listener_rule.production]
}

resource "aws_ecs_service" "worker" {
  name                   = "${var.name_prefix}-worker"
  cluster                = aws_ecs_cluster.main.id
  task_definition        = aws_ecs_task_definition.worker.arn
  desired_count          = var.worker_min_tasks
  launch_type            = "FARGATE"
  enable_execute_command = false
  propagate_tags         = "SERVICE"
  wait_for_steady_state  = true

  # Rolling update: start new tasks first (200%), never drop below full capacity (100%).
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  network_configuration {
    subnets          = var.task_subnet_ids
    security_groups  = [aws_security_group.worker_tasks.id]
    assign_public_ip = var.assign_public_ip
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  lifecycle {
    ignore_changes = [desired_count]
  }
}

# Alarm used by the API deployment to decide on rollback.
resource "aws_cloudwatch_metric_alarm" "api_5xx" {
  alarm_name          = "${var.name_prefix}-api-5xx"
  alarm_description   = "API containers are returning server errors. Triggers automatic deployment rollback."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  dimensions          = { LoadBalancer = aws_lb.main.arn_suffix }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [var.alarm_topic_arn]
}
