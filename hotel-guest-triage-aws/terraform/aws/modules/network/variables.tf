variable "name_prefix" {
  type = string
}

variable "cidr_block" {
  description = "VPC address range. Use a different range per environment so they could be peered later."
  type        = string
}

variable "enable_nat_gateway" {
  description = "true = tasks in private subnets behind a NAT Gateway (production pattern, extra hourly cost)."
  type        = bool
}

variable "kms_key_arn" {
  type = string
}

variable "permissions_boundary_arn" {
  type = string
}

variable "flow_log_retention_days" {
  type    = number
  default = 7
}
