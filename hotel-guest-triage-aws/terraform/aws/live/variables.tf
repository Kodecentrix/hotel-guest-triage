variable "region" {
  type    = string
  default = "us-east-1"
}

variable "project" {
  type    = string
  default = "hotel-triage"
}

variable "environment" {
  description = "dev or prod"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be dev or prod."
  }
}

variable "image_tag" {
  description = "Image tag to deploy. The pipeline passes the git commit SHA. No default on purpose: you must choose."
  type        = string
}

variable "staff_email" {
  type = string
  default = "ogochukwujacinta@18@gmail.com, harrietokuofu1@gmail.com, thankgodntem@yahoo.com, benita.uj@gmail.com"
}

variable "alarm_email" {
  type = string
  default = "ogochukwujacinta@18@gmail.com"
}

# ---- network and edge

variable "vpc_cidr" {
  type = string

}

variable "enable_nat_gateway" {
  description = "true = tasks in private subnets behind NAT (production pattern, hourly cost)."
  type        = bool
}

variable "certificate_arn" {
  description = "ACM certificate ARN for HTTPS. Leave empty for HTTP only (learning)."
  type        = string
  default     = ""
}

variable "enable_waf" {
  type = bool
  default = true
}

variable "waf_rate_limit" {
  type    = number
  default = 2000
}

# ---- AI

variable "model_id" {
  description = "Bedrock geographic inference profile ID."
  type        = string
  default     = "us.amazon.nova-micro-v1:0"
}

variable "model_destination_regions" {
  type    = list(string)
  default = ["us-east-1", "us-east-2", "us-west-2"]
}

variable "confidence_threshold" {
  type    = number
  default = 0.75
}

# ---- capacity and release

variable "api_min_tasks" {
  type = number
  default = 1
}

variable "api_max_tasks" {
  type = number
  default = 5
}

variable "worker_min_tasks" {
  type = number
}

variable "worker_max_tasks" {
  description = "Upper limit for worker scale out. Your main bottleneck knob in load tests."
  type        = number
}

variable "bake_time_minutes" {
  type = number
}

# ---- operations

variable "response_slo_ms" {
  type    = number
  default = 5000
}

variable "message_ttl_days" {
  type    = number
  default = 7
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "create_budget" {
  type = bool
}

variable "monthly_budget_usd" {
  type    = number
  default = 50
}

# ---- resilience (shared values in envs/common.tfvars)

variable "fallback_model_id" {
  description = "Backup Bedrock model used when the primary is throttled. Empty = no backup."
  type        = string
  default     = "us.amazon.nova-lite-v1:0"
}

variable "enable_offsite_backup" {
  description = "Nightly backup to Oracle Cloud. Turn on after storing the Oracle URL in the secret."
  type        = bool
  default     = false
}
