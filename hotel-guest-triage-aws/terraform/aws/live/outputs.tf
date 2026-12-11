output "api_url" {
  value = module.ecs.api_url
}

output "cluster_name" {
  value = module.ecs.cluster_name
}

output "api_service_name" {
  value = module.ecs.api_service_name
}

output "worker_service_name" {
  value = module.ecs.worker_service_name
}

output "tickets_table_name" {
  description = "Set as TICKETS_TABLE for the staff CLI."
  value       = module.data.tickets_table_name
}

output "queue_name" {
  value = module.messaging.queue_name
}

output "dashboard_name" {
  value = module.monitoring.dashboard_name
}

output "backup_secret_name" {
  description = "Store the Oracle write only URL here (see README)."
  value       = module.ecs.backup_secret_name
}
