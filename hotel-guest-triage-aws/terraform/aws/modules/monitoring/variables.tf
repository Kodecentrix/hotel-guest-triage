variable "name_prefix" {
  type = string
}

variable "project" {
  type = string
}

variable "metric_namespace" {
  type = string
}

variable "alarm_topic_arn" {
  type = string
}

variable "queue_name" {
  type = string
}

variable "dlq_name" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "api_service_name" {
  type = string
}

variable "worker_service_name" {
  type = string
}

variable "alb_arn_suffix" {
  type = string
}

variable "model_id" {
  type = string
}

variable "response_slo_ms" {
  type = number
}

variable "create_budget" {
  type = bool
}

variable "monthly_budget_usd" {
  type = number
}

variable "budget_email" {
  type = string
}

variable "backup_enabled" {
  type    = bool
  default = false
}
