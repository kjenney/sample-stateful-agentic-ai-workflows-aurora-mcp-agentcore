include "root" {
  path = "../../../terragrunt.hcl"
}

locals {
  env = read_terragrunt_config("../terragrunt.hcl").locals
}

dependency "aurora" {
  config_path = "../aurora"

  mock_outputs = {
    cluster_arn = "arn:aws:rds:us-east-1:000000000000:cluster:pending"
  }
  mock_outputs_merge_strategy_with_state = "shallow"
}

terraform {
  source = "../../../modules/identity"
}

inputs = {
  name_prefix         = local.env.name_prefix
  environment         = local.env.environment
  aws_region          = local.env.aws_region
  domain_prefix       = local.env.cognito_domain_prefix
  callback_urls       = local.env.cognito_callback_urls
  logout_urls         = local.env.cognito_logout_urls
  cluster_arn         = dependency.aurora.outputs.cluster_arn
  database            = "meridian"
  identity_secret_arn = local.env.identity_secret_arn
}