# Bootstrap: account level foundations, created ONCE with local state.
#   state.tf     S3 bucket for Terraform state (all environments)
#   ecr.tf       container registry shared by dev and prod (one image, promoted)
#   boundary.tf  permissions boundary every workload role must carry
#   github.tf    GitHub OIDC provider + plan role + deploy role
#
# Why a separate root? These things must exist BEFORE any environment can be deployed,
# and they change rarely. Keeping them apart also limits the blast radius of mistakes.

terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.4"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Layer     = "bootstrap"
    }
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}
