# ---------------------------------------------------------------------------
# Root Terragrunt configuration shared by every environment and unit.
#
# State backend: one S3 object per unit (key = path relative to this file)
# with S3-native locking (Terraform >= 1.6), so no DynamoDB lock table is
# needed. Set MERIDIAN_TF_STATE_BUCKET to a globally unique bucket name
# before the first apply; scripts/bootstrap-state.sh creates it.
#
# Offline validation (no AWS credentials): TG_STATE_BACKEND=local
#   cd env/dev && terragrunt run-all init && terragrunt run-all validate
# ---------------------------------------------------------------------------

locals {
  state_backend = get_env("TG_STATE_BACKEND", "s3")
  aws_region    = get_env("AWS_REGION", "us-east-1")
}

remote_state {
  backend = local.state_backend

  config = local.state_backend == "s3" ? {
    bucket       = get_env("MERIDIAN_TF_STATE_BUCKET", "meridian-tfstate-CHANGE-ME")
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = local.aws_region
    encrypt      = true
    use_lockfile = true
  } : {}
}

# Provider + required providers generated into every unit's Terraform cache.
generate "generated_providers" {
  path      = "_generated_providers.tf"
  if_exists = "overwrite_terragrunt"

  contents = <<-EOT
    terraform {
      required_version = ">= 1.6.0"

      # Terragrunt fills this in from the remote_state block above.
      backend "${local.state_backend}" {}

      required_providers {
        aws = {
          source  = "hashicorp/aws"
          # 6.17 introduced the Bedrock AgentCore resources used by the agentcore unit.
          version = ">= 6.17.0, < 7.0.0"
        }
        archive = {
          source  = "hashicorp/archive"
          version = ">= 2.4.0"
        }
        random = {
          source  = "hashicorp/random"
          version = ">= 3.6.0"
        }
      }
    }

    provider "aws" {
      region = var.aws_region

      default_tags {
        tags = {
          Project     = "meridian"
          Environment = var.environment
          ManagedBy   = "terragrunt"
        }
      }
    }
  EOT
}