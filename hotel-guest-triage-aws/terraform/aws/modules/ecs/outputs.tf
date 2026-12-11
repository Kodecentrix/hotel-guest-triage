output "api_url" {
  value = "${local.https ? "https" : "http"}://${aws_lb.main.dns_name}"
}

output "alb_arn_suffix" {
  value = aws_lb.main.arn_suffix
}

output "cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "api_service_name" {
  value = aws_ecs_service.api.name
}

output "worker_service_name" {
  value = aws_ecs_service.worker.name
}

output "backup_secret_name" {
  value = aws_secretsmanager_secret.backup_par.name
}
