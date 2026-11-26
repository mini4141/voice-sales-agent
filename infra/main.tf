terraform {
  required_version = ">= 1.9"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
  # State stays local (infra/terraform.tfstate is gitignored).
}

# Credentials come from the AWS_PROFILE=voice-sales-agent-deployer set by scripts/deploy.sh.
provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "voice-sales-agent"
      Ephemeral = "true"
      ManagedBy = "terraform"
      Owner     = "alvieirvansyah"
    }
  }
}

data "aws_caller_identity" "me" {}
data "aws_availability_zones" "az" { state = "available" }

resource "random_password" "db" {
  length  = 24
  special = false
}
resource "random_password" "service_token" {
  length  = 32
  special = false
}
resource "random_password" "jwt" {
  length  = 48
  special = false
}
resource "random_password" "secret_key_base" {
  length  = 96
  special = false
}
resource "random_password" "ar_primary" {
  length  = 32
  special = false
}
resource "random_password" "ar_deterministic" {
  length  = 32
  special = false
}
resource "random_password" "ar_salt" {
  length  = 32
  special = false
}
resource "random_password" "webhook" {
  length  = 32
  special = false
}
resource "random_id" "suffix" { byte_length = 4 }
