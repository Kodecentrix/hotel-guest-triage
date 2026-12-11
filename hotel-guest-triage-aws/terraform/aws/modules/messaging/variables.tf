variable "name_prefix" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "visibility_timeout_seconds" {
  description = "How long a message stays hidden while a worker processes it. Keep it at least 6x the worker timeout."
  type        = number
}

variable "max_receive_count" {
  description = "How many times a message is retried before it moves to the DLQ."
  type        = number
  default     = 3
}

variable "staff_email" {
  description = "Email that receives new ticket alerts."
  type        = string
}

variable "alarm_email" {
  description = "Email that receives CloudWatch alarm notifications."
  type        = string
}
