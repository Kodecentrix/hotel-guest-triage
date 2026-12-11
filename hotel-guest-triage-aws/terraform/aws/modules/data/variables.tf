variable "name_prefix" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "faq_file_path" {
  description = "Local path to the hotel FAQ markdown file."
  type        = string
}
