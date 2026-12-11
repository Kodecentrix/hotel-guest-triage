variable "name_prefix" {
  type = string
}

variable "image" {
  description = "Full image URI with tag, for example 123456789012.dkr.ecr.us-east-1.amazonaws.com/hotel-triage-app:3f9c2a1"
  type        = string
}

# ---- network

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "task_subnet_ids" {
  description = "Where tasks run: private subnets when NAT is on, public subnets when it is off."
  type        = list(string)
}

variable "assign_public_ip" {
  description = "Must be true when tasks run in public subnets (no NAT), so they can reach AWS APIs."
  type        = bool
}

variable "certificate_arn" {
  description = "ACM certificate for HTTPS. Empty = HTTP only (learning only, never for real guest data)."
  type        = string
  default     = ""
}

variable "enable_waf" {
  type = bool
}

variable "waf_rate_limit" {
  description = "Max requests per IP in a 5 minute window before WAF blocks it."
  type        = number
  default     = 2000
}

variable "alb_deletion_protection" {
  type    = bool
  default = false
}

# ---- security

variable "kms_key_arn" {
  type = string
}

variable "permissions_boundary_arn" {
  type = string
}

variable "alarm_topic_arn" {
  type = string
}

# ---- app wiring

variable "metric_namespace" {
  type = string
}

variable "queue_arn" {
  type = string
}

variable "queue_url" {
  type = string
}

variable "queue_name" {
  type = string
}

variable "staff_topic_arn" {
  type = string
}

variable "messages_table_name" {
  type = string
}

variable "messages_table_arn" {
  type = string
}

variable "tickets_table_name" {
  type = string
}

variable "tickets_table_arn" {
  type = string
}

variable "faq_bucket_name" {
  type = string
}

variable "faq_object_key" {
  type = string
}

variable "model_id" {
  type = string
}

variable "model_destination_regions" {
  type = list(string)
}

variable "guardrail_id" {
  type = string
}

variable "guardrail_arn" {
  type = string
}

variable "guardrail_version" {
  type = string
}

variable "confidence_threshold" {
  type = number
}

variable "message_ttl_days" {
  type = number
}

variable "log_retention_days" {
  type = number
}

# ---- sizing and scaling

variable "api_cpu" {
  type    = number
  default = 256 # 0.25 vCPU
}

variable "api_memory" {
  type    = number
  default = 512
}

variable "worker_cpu" {
  type    = number
  default = 256
}

variable "worker_memory" {
  type    = number
  default = 512
}

variable "api_min_tasks" {
  type = number
}

variable "api_max_tasks" {
  type = number
}

variable "worker_min_tasks" {
  type = number
}

variable "worker_max_tasks" {
  type = number
}

variable "worker_threads" {
  description = "Messages each worker task processes at the same time."
  type        = number
  default     = 4
}

variable "worker_scale_out_backlog" {
  description = "Visible messages that trigger a worker scale out."
  type        = number
  default     = 20
}

variable "bake_time_minutes" {
  description = "Minutes blue and green both run after the traffic switch, ready for instant rollback."
  type        = number
}

# ---- resilience

variable "fallback_model_id" {
  description = "Backup Bedrock inference profile ID, for example us.amazon.nova-lite-v1:0. Empty = no backup model."
  type        = string
  default     = ""
}

variable "enable_offsite_backup" {
  description = "Schedule the nightly backup to Oracle Cloud. Turn on after storing the URL in the secret."
  type        = bool
  default     = false
}
