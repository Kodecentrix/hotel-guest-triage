# Daily offsite backup of the tickets table to Oracle Cloud.
#
#   EventBridge Scheduler (02:00 Lagos time) -> runs a one off ECS task -> python -m triage.backup
#   The task reads the Oracle write only URL from Secrets Manager and uploads a gzip file.
#
# Off by default (enable_offsite_backup = false): the secret is empty until you store the
# Oracle URL in it. Turn it on after that, or every nightly run would fail and alarm.

resource "aws_secretsmanager_secret" "backup_par" {
  name                    = "${var.name_prefix}/oci-backup-par-url"
  description             = "Oracle Object Storage write only pre-authenticated request URL"
  kms_key_id              = var.kms_key_arn
  recovery_window_in_days = 0 # learning setting: allows immediate re-create after destroy
}

resource "aws_cloudwatch_log_group" "backup" {
  name              = "/ecs/${var.name_prefix}/backup"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
}

# The execution role (ECS agent) fetches the secret and injects it as an env variable.
data "aws_iam_policy_document" "execution_secret" {
  statement {
    sid       = "ReadBackupSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.backup_par.arn]
  }

  statement {
    sid       = "DecryptBackupSecret"
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "execution_secret" {
  name   = "backup-secret"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution_secret.json
}

# The backup task can READ tickets and nothing else.
resource "aws_iam_role" "backup_task" {
  name                 = "${var.name_prefix}-backup-task"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_trust.json
  permissions_boundary = var.permissions_boundary_arn
}

data "aws_iam_policy_document" "backup_task" {
  statement {
    sid       = "ReadTickets"
    actions   = ["dynamodb:Scan"]
    resources = [var.tickets_table_arn]
  }

  statement {
    sid       = "DecryptTable"
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "backup_task" {
  name   = "backup"
  role   = aws_iam_role.backup_task.id
  policy = data.aws_iam_policy_document.backup_task.json
}

resource "aws_ecs_task_definition" "backup" {
  family                   = "${var.name_prefix}-backup"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.backup_task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  volume {
    name = "tmp"
  }

  container_definitions = jsonencode([
    merge(local.hardening, {
      name      = "backup"
      image     = var.image
      essential = true
      command   = ["python", "-m", "triage.backup"]
      environment = [
        { name = "AWS_REGION", value = local.region },
        { name = "SERVICE_NAME", value = "backup" },
        { name = "METRIC_NAMESPACE", value = var.metric_namespace },
        { name = "TICKETS_TABLE", value = var.tickets_table_name },
      ]
      # Injected from Secrets Manager at start. Never in the task definition, never in state.
      secrets = [
        { name = "BACKUP_PAR_URL", valueFrom = aws_secretsmanager_secret.backup_par.arn },
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.backup.name
          awslogs-region        = local.region
          awslogs-stream-prefix = "backup"
        }
      }
    })
  ])
}

# ---------------------------------------------------------------- schedule

data "aws_iam_policy_document" "scheduler_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  count = var.enable_offsite_backup ? 1 : 0

  name                 = "${var.name_prefix}-backup-scheduler"
  assume_role_policy   = data.aws_iam_policy_document.scheduler_trust.json
  permissions_boundary = var.permissions_boundary_arn
}

data "aws_iam_policy_document" "scheduler" {
  statement {
    sid       = "RunBackupTask"
    actions   = ["ecs:RunTask"]
    resources = ["arn:aws:ecs:${local.region}:${local.account_id}:task-definition/${aws_ecs_task_definition.backup.family}:*"]
  }

  statement {
    sid       = "PassTaskRoles"
    actions   = ["iam:PassRole"]
    resources = [aws_iam_role.execution.arn, aws_iam_role.backup_task.arn]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  count = var.enable_offsite_backup ? 1 : 0

  name   = "run-backup"
  role   = aws_iam_role.scheduler[0].id
  policy = data.aws_iam_policy_document.scheduler.json
}

resource "aws_scheduler_schedule" "backup" {
  count = var.enable_offsite_backup ? 1 : 0

  name                         = "${var.name_prefix}-offsite-backup"
  schedule_expression          = "cron(0 2 * * ? *)"
  schedule_expression_timezone = "Africa/Lagos"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_ecs_cluster.main.arn
    role_arn = aws_iam_role.scheduler[0].arn

    ecs_parameters {
      task_definition_arn = aws_ecs_task_definition.backup.arn
      launch_type         = "FARGATE"

      network_configuration {
        subnets          = var.task_subnet_ids
        security_groups  = [aws_security_group.worker_tasks.id] # outbound HTTPS only
        assign_public_ip = var.assign_public_ip
      }
    }
  }
}
