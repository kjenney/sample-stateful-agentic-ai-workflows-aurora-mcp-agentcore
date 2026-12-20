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

dependency "identity" {
  config_path = "../identity"

  mock_outputs = {
    user_pool_id  = "us-east-1_pending"
    app_client_id = "pendingclientid"
  }
  mock_outputs_merge_strategy_with_state = "shallow"
}

terraform {
  source = "../../../modules/agentcore"
}

inputs = {
  name_prefix           = local.env.name_prefix
  environment           = local.env.environment
  aws_region            = local.env.aws_region
  cluster_arn           = dependency.aurora.outputs.cluster_arn
  database              = "meridian"
  auth_mode             = local.env.agentcore_auth_mode
  cognito_user_pool_id  = dependency.identity.outputs.user_pool_id
  cognito_app_client_id = dependency.identity.outputs.app_client_id

  bedrock_model_id     = local.env.bedrock_model_id
  embedding_model      = local.env.embedding_model
  rerank_model         = local.env.rerank_model
  budget_ceiling_cents = local.env.budget_ceiling_cents

  gateway_secret_arn  = local.env.gateway_secret_arn
  workflow_secret_arn = local.env.workflow_secret_arn
  catalog_secret_arn  = local.env.catalog_secret_arn
}