terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.4" # native ECS blue/green (advanced_configuration) arrived in 6.4.0
    }
  }
}
