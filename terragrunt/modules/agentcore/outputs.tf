output "gateway_id" {
  description = "Gateway ID. MERIDIAN_GATEWAY_ID for the Runtimes and scripts/sync_agentcore_env.py."
  value       = aws_bedrockagentcore_gateway.main.gateway_id
}

output "gateway_arn" {
  description = "Gateway ARN."
  value       = aws_bedrockagentcore_gateway.main.gateway_arn
}

output "gateway_url" {
  description = "AGENTCORE_GATEWAY_URL for meridian/.env."
  value       = aws_bedrockagentcore_gateway.main.gateway_url
}

output "policy_engine_id" {
  description = "Policy engine ID. MERIDIAN_POLICY_ENGINE_ID for the Runtimes."
  value       = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
}

output "policy_engine_arn" {
  description = "Policy engine ARN."
  value       = aws_bedrockagentcore_policy_engine.governance.policy_engine_arn
}

output "concierge_runtime_arn" {
  description = "AGENTCORE_RUNTIME_ARN for meridian/.env."
  value       = aws_bedrockagentcore_agent_runtime.concierge.agent_runtime_arn
}

output "workflow_runtime_arn" {
  description = "AGENTCORE_WORKFLOW_RUNTIME_ARN for meridian/.env."
  value       = aws_bedrockagentcore_agent_runtime.workflow.agent_runtime_arn
}

output "memory_id" {
  description = "AgentCore Memory ID."
  value       = aws_bedrockagentcore_memory.session.id
}

output "catalog_lambda_arn" {
  description = "meridian-catalog-tools Lambda ARN (the MeridianCatalog target's function)."
  value       = aws_lambda_function.catalog_tools.arn
}

output "holds_lambda_arn" {
  description = "Holds Lambda ARN (the MeridianHolds target's function)."
  value       = aws_lambda_function.holds_tools.arn
}

output "runtime_artifact_bucket" {
  description = "S3 bucket holding the Runtime code artifacts. Upload the packaged zips here (see README)."
  value       = local.concierge_bucket
}