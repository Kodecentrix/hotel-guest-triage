# Four roles, each with one job. Every role carries the permissions boundary.
#
#   execution role  used by the ECS AGENT: pull the image from ECR, write logs
#   api task role   used by the API CODE: write status rows, send to the queue
#   worker task role used by the WORKER CODE: queue, tables, SNS, FAQ, Bedrock
#   infra role      used by ECS itself to shift ALB traffic during blue/green
#
# Execution role vs task role is a classic interview question. Learn the difference.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region

  # The primary model and (if set) the backup model. Each gets the same two permissions:
  # its inference profile, and its foundation model in every destination region.
  model_ids = compact(distinct([var.model_id, var.fallback_model_id]))

  inference_profile_arns = [
    for m in local.model_ids : "arn:aws:bedrock:${local.region}:${local.account_id}:inference-profile/${m}"
  ]
  foundation_model_arns = flatten([
    for m in local.model_ids : [
      for r in var.model_destination_regions :
      "arn:aws:bedrock:${r}::foundation-model/${replace(m, "/^(us|eu|apac|global)\\./", "")}"
    ]
  ])
}

data "aws_iam_policy_document" "ecs_tasks_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }

    # Confused deputy protection: only ECS tasks in THIS account may use the role.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

# ---------------------------------------------------------------- execution role

resource "aws_iam_role" "execution" {
  name                 = "${var.name_prefix}-ecs-execution"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_trust.json
  permissions_boundary = var.permissions_boundary_arn
}

resource "aws_iam_role_policy_attachment" "execution" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# ---------------------------------------------------------------- api task role

resource "aws_iam_role" "api_task" {
  name                 = "${var.name_prefix}-api-task"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_trust.json
  permissions_boundary = var.permissions_boundary_arn
}

data "aws_iam_policy_document" "api_task" {
  statement {
    sid       = "StatusRows"
    actions   = ["dynamodb:PutItem", "dynamodb:GetItem"]
    resources = [var.messages_table_arn]
  }

  statement {
    sid       = "SendToQueue"
    actions   = ["sqs:SendMessage"]
    resources = [var.queue_arn]
  }

  statement {
    sid       = "UseProjectKey"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "api_task" {
  name   = "api"
  role   = aws_iam_role.api_task.id
  policy = data.aws_iam_policy_document.api_task.json
}

# ---------------------------------------------------------------- worker task role
# Notice what is NOT here: no payment API, no booking system, no DeleteItem,
# no wildcard Bedrock access. A tricked model can only create a ticket.

resource "aws_iam_role" "worker_task" {
  name                 = "${var.name_prefix}-worker-task"
  assume_role_policy   = data.aws_iam_policy_document.ecs_tasks_trust.json
  permissions_boundary = var.permissions_boundary_arn
}

data "aws_iam_policy_document" "worker_task" {
  statement {
    sid       = "ConsumeQueue"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:ChangeMessageVisibility", "sqs:GetQueueAttributes"]
    resources = [var.queue_arn]
  }

  statement {
    sid       = "UpdateStatusRow"
    actions   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
    resources = [var.messages_table_arn]
  }

  statement {
    sid       = "CreateTicket"
    actions   = ["dynamodb:PutItem"]
    resources = [var.tickets_table_arn]
  }

  statement {
    sid       = "NotifyStaff"
    actions   = ["sns:Publish"]
    resources = [var.staff_topic_arn]
  }

  statement {
    sid       = "ReadFaq"
    actions   = ["s3:GetObject"]
    resources = ["arn:aws:s3:::${var.faq_bucket_name}/${var.faq_object_key}"]
  }

  # Cross region inference needs permission on the inference profile...
  statement {
    sid       = "InvokeViaInferenceProfile"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = local.inference_profile_arns
  }

  # ...AND on the model in each destination region, only when called through our profile.
  statement {
    sid       = "InvokeFoundationModelThroughProfile"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = local.foundation_model_arns

    condition {
      test     = "StringLike"
      variable = "bedrock:InferenceProfileArn"
      values   = local.inference_profile_arns
    }
  }

  statement {
    sid       = "UseGuardrail"
    actions   = ["bedrock:ApplyGuardrail"]
    resources = [var.guardrail_arn]
  }

  statement {
    sid       = "UseProjectKey"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "worker_task" {
  name   = "worker"
  role   = aws_iam_role.worker_task.id
  policy = data.aws_iam_policy_document.worker_task.json
}

# ---------------------------------------------------------------- blue/green infrastructure role

data "aws_iam_policy_document" "ecs_service_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ecs_infrastructure" {
  name                 = "${var.name_prefix}-ecs-infra"
  assume_role_policy   = data.aws_iam_policy_document.ecs_service_trust.json
  permissions_boundary = var.permissions_boundary_arn
}

resource "aws_iam_role_policy_attachment" "ecs_infrastructure" {
  role       = aws_iam_role.ecs_infrastructure.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonECSInfrastructureRolePolicyForLoadBalancers"
}
