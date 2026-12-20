include "root" {
  path = "../../../terragrunt.hcl"
}

locals {
  env = read_terragrunt_config("../terragrunt.hcl").locals
}

dependency "aurora" {
  config_path = "../aurora"

  mock_outputs = {
    cluster_arn            = "arn:aws:rds:us-east-1:000000000000:cluster:pending"
    master_user_secret_arn = "arn:aws:secretsmanager:us-east-1:000000000000:secret:pending"
  }
  mock_outputs_merge_strategy_with_state = "shallow"
}

dependency "identity" {
  config_path = "../identity"

  mock_outputs = {
    hosted_ui_domain = "meridian-dev.auth.us-east-1.amazoncognito.com"
  }
  mock_outputs_merge_strategy_with_state = "shallow"
}

dependency "agentcore" {
  config_path = "../agentcore"

  mock_outputs = {
    gateway_url           = "https://pending.gateway.bedrock-agentcore.us-east-1.amazonaws.com"
    concierge_runtime_arn = "pending"
    workflow_runtime_arn  = "pending"
  }
  mock_outputs_merge_strategy_with_state = "shallow"
}

terraform {
  source = "../../../modules/web"
}

inputs = {
  name_prefix           = local.env.name_prefix
  environment           = local.env.environment
  aws_region            = local.env.aws_region
  cognito_host          = dependency.identity.outputs.hosted_ui_domain
  cluster_arn           = dependency.aurora.outputs.cluster_arn
  backend_secret_arn    = local.env.backend_secret_arn
  create_backend        = local.env.web_create_backend
  backend_image_uri     = local.env.backend_image_uri
  backend_url           = local.env.backend_url
  gateway_url           = dependency.agentcore.outputs.gateway_url
  concierge_runtime_arn = dependency.agentcore.outputs.concierge_runtime_arn
  workflow_runtime_arn  = dependency.agentcore.outputs.workflow_runtime_arn
  auth_mode             = local.env.agentcore_auth_mode
  bedrock_model_id      = local.env.bedrock_model_id
  embedding_model       = local.env.embedding_model
  rerank_model          = local.env.rerank_model
  budget_ceiling_cents  = local.env.budget_ceiling_cents
}