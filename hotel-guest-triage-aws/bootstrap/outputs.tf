# You will copy these into GitHub repository variables (Settings > Secrets and variables > Actions > Variables).

output "state_bucket_name" {
  description = "GitHub variable TF_STATE_BUCKET, and the bucket in terraform/live/envs/*.backend.hcl"
  value       = aws_s3_bucket.state.bucket
}

output "ecr_repository_name" {
  description = "GitHub variable ECR_REPOSITORY"
  value       = aws_ecr_repository.app.name
}

output "ecr_repository_url" {
  value = aws_ecr_repository.app.repository_url
}

output "github_plan_role_arn" {
  description = "GitHub variable AWS_PLAN_ROLE_ARN"
  value       = aws_iam_role.github_plan.arn
}

output "github_deploy_role_arn" {
  description = "GitHub variable AWS_DEPLOY_ROLE_ARN"
  value       = aws_iam_role.github_deploy.arn
}

output "workload_boundary_arn" {
  value = aws_iam_policy.workload_boundary.arn
}
