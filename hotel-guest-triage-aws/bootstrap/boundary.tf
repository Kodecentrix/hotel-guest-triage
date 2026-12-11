# Permissions boundary: the MAXIMUM permissions any workload role in this project can ever have.
#
# The problem it solves: the CI deploy role must be able to create IAM roles (for ECS tasks).
# Without a boundary, a compromised pipeline could create an admin role and take over the account.
# With it, the deploy role can only create roles that carry this boundary, and a role's
# effective permissions are the OVERLAP of its own policy and the boundary.
# So even "AdministratorAccess" attached to such a role is capped to the list below.

data "aws_iam_policy_document" "workload_boundary" {
  statement {
    sid = "AppDataPlane"
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:Query",
      "dynamodb:Scan",
      "secretsmanager:GetSecretValue",
      "sqs:SendMessage",
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:ChangeMessageVisibility",
      "sqs:GetQueueAttributes",
      "sns:Publish",
      "s3:GetObject",
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:ApplyGuardrail",
      "kms:Decrypt",
      "kms:Encrypt",
      "kms:GenerateDataKey",
      "xray:PutTraceSegments",
      "xray:PutTelemetryRecords",
    ]
    resources = ["*"]
  }

  # What ECS needs to pull images and write logs (task execution role).
  statement {
    sid = "EcsExecution"
    actions = [
      "ecr:GetAuthorizationToken",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchCheckLayerAvailability",
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
    ]
    resources = ["*"]
  }

  # What EventBridge Scheduler needs to start the nightly backup task.
  statement {
    sid       = "SchedulerRunTask"
    actions   = ["ecs:RunTask", "iam:PassRole"]
    resources = ["*"]
  }

  # What ECS needs to shift ALB traffic during blue/green deployments (infrastructure role).
  statement {
    sid       = "EcsBlueGreenTrafficShift"
    actions   = ["elasticloadbalancing:*", "ec2:Describe*"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "workload_boundary" {
  name        = "${var.project}-workload-boundary"
  description = "Maximum permissions for any ${var.project} workload role"
  policy      = data.aws_iam_policy_document.workload_boundary.json
}
