variable "cluster_arn" {
  description = "Aurora cluster ARN the Runtimes and tool Lambdas reach through the Data API."
  type        = string
}

variable "database" {
  description = "Aurora database name."
  type        = string
  default     = "meridian"
}

variable "auth_mode" {
  description = "MERIDIAN_AGENTCORE_AUTH: iam (trusted workload) or jwt (signed-in traveler with Cognito + Cedar binding)."
  type        = string
  default     = "iam"

  validation {
    condition     = contains(["iam", "jwt"], var.auth_mode)
    error_message = "auth_mode must be iam or jwt."
  }
}

variable "cognito_user_pool_id" {
  description = "Cognito user pool ID for the Runtime and Gateway JWT authorizers (jwt mode)."
  type        = string
  default     = ""
}

variable "cognito_app_client_id" {
  description = "Cognito meridian-web client ID, the allowed audience/client of the JWT authorizers (jwt mode)."
  type        = string
  default     = ""
}

variable "gateway_secret_arn" {
  description = "The meridian_gateway login's secret ARN (holds Lambda). Empty looks up meridian/aurora/gateway-login by name."
  type        = string
  default     = ""
}

variable "workflow_secret_arn" {
  description = "The meridian_workflow login's secret ARN (Workflow Runtime). Empty looks up meridian/aurora/workflow-login by name."
  type        = string
  default     = ""
}

variable "catalog_secret_arn" {
  description = "The meridian_catalog login's secret ARN (catalog Lambda). Empty looks up meridian/aurora/catalog-login by name."
  type        = string
  default     = ""
}

variable "bedrock_model_id" {
  description = "The Concierge's chat model: a global inference profile id (global.<model>)."
  type        = string
  default     = "global.anthropic.claude-sonnet-5-5"
}

variable "embedding_model" {
  description = "Embedding model id, in-Region foundation-model form."
  type        = string
  default     = "cohere.embed-v4:0"
}

variable "rerank_model" {
  description = "Rerank model id, in-Region foundation-model form."
  type        = string
  default     = "cohere.rerank-v3-5:0"
}

variable "budget_ceiling_cents" {
  description = "Whole-trip default budget ceiling in cents (backend/agents/budget.py DEFAULT_CENTS = 400000)."
  type        = number
  default     = 400000
}

variable "gateway_name" {
  description = "Gateway name. Keep it unique in the Region across environments."
  type        = string
  default     = "meridian-aurora"
}

variable "concierge_runtime_name" {
  description = "Concierge Runtime name (agentcore.template.json)."
  type        = string
  default     = "MeridianConcierge"
}

variable "workflow_runtime_name" {
  description = "Workflow Runtime name (agentcore.template.json)."
  type        = string
  default     = "MeridianWorkflow"
}

variable "memory_name" {
  description = "AgentCore Memory name (agentcore.template.json memories[0])."
  type        = string
  default     = "meridian_session"
}

variable "catalog_function_name" {
  description = "Catalog Lambda name. The runbook and the Gateway target reference meridian-catalog-tools."
  type        = string
  default     = "meridian-catalog-tools"
}

variable "runtime_artifact_bucket" {
  description = "Existing S3 bucket for Runtime code artifacts. Empty creates a versioned bucket for this stack."
  type        = string
  default     = ""
}

variable "concierge_artifact_key" {
  description = "S3 key (including file name) of the Concierge Runtime code zip, e.g. MeridianConcierge/latest.zip."
  type        = string
  default     = "MeridianConcierge/latest.zip"
}

variable "workflow_artifact_key" {
  description = "S3 key (including file name) of the Workflow Runtime code zip."
  type        = string
  default     = "MeridianWorkflow/latest.zip"
}

variable "concierge_container_uri" {
  description = "ECR image URI for the Concierge Runtime. Non-empty switches the artifact from S3 code to a container."
  type        = string
  default     = ""
}

variable "workflow_container_uri" {
  description = "ECR image URI for the Workflow Runtime."
  type        = string
  default     = ""
}

variable "extra_runtime_env" {
  description = "Extra environment variables merged into both Runtimes."
  type        = map(string)
  default     = {}
}

variable "catalog_function_dir" {
  description = "Repo directory holding the catalog Lambda's lambda_function.py. Empty defaults to meridian/meridian_agentcore/agentcore/gateway_targets/meridian_catalog."
  type        = string
  default     = ""
}

variable "holds_function_dir" {
  description = "Repo directory holding the holds Lambda's lambda_function.py. Empty defaults to meridian/meridian_agentcore/agentcore/gateway_targets/meridian_holds."
  type        = string
  default     = ""
}

variable "name_prefix" {
  description = "Name prefix for every resource in the stack."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*[a-z0-9]$", var.name_prefix)) && length(var.name_prefix) <= 30
    error_message = "name_prefix must be lowercase letters, digits and hyphens, not start or end with a hyphen, and be at most 30 characters."
  }
}

variable "environment" {
  description = "Environment name used in default tags."
  type        = string
  default     = "dev"
}

variable "aws_region" {
  description = "AWS Region every unit deploys into."
  type        = string
  default     = "us-east-1"
}