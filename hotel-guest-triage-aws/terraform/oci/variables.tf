variable "tenancy_ocid" {
  description = "Your tenancy OCID (in ~/.oci/config)."
  type        = string
}

variable "region" {
  description = "Your OCI home region, for example uk-london-1 or af-johannesburg-1."
  type        = string
}

variable "oci_profile" {
  description = "Profile name in ~/.oci/config."
  type        = string
  default     = "DEFAULT"
}

variable "name" {
  type    = string
  default = "hotel-triage"
}

variable "admin_cidr" {
  description = "Your public IP as a /32, for example 102.89.10.20/32. Only this address can reach SSH and Grafana."
  type        = string

  validation {
    condition     = can(cidrhost(var.admin_cidr, 0)) && var.admin_cidr != "0.0.0.0/0"
    error_message = "Use your own IP as a /32. Opening SSH to the whole internet is not allowed here."
  }
}

variable "ssh_public_key" {
  description = "Contents of your SSH public key (~/.ssh/id_ed25519.pub)."
  type        = string
}

variable "backup_par_expires" {
  description = "RFC 3339 expiry for the write only backup URL, for example 2027-06-30T00:00:00Z."
  type        = string
}

variable "instance_shape" {
  description = "VM.Standard.A1.Flex (Arm). If Oracle says 'Out of host capacity', try another availability domain or VM.Standard.E2.1.Micro."
  type        = string
  default     = "VM.Standard.A1.Flex"
}

variable "instance_ocpus" {
  type    = number
  default = 1
}

variable "instance_memory_gb" {
  type    = number
  default = 6
}

variable "availability_domain_index" {
  type    = number
  default = 0
}
