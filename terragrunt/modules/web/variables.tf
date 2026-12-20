variable "cognito_host" {
  description = "Cognito hosted UI domain, added to the CSP connect-src (empty for a signed-out build)."
  type        = string
  default     = ""
}

variable "cluster_arn" {
  description = "Aurora cluster ARN passed through to the backend container."
  type        = string
}

variable "database" {
  description = "Aurora database name."
  type        = string
  default     = "meridian"
}

variable "backend_secret_arn" {
  description = "The meridian_backend login's secret ARN (AURORA_BACKEND_SECRET_ARN). Empty looks up meridian/aurora/backend-login by name."
  type        = string
  default     = ""
}

variable "bedrock_model_id" {
  description = "The chat model's global inference profile id."
  type        = string
  default     = "global.anthropic.claude-sonnet-5-5"
}

variable "embedding_model" {
  description = "Embedding model id."
  type        = string
  default     = "cohere.embed-v4:0"
}

variable "rerank_model" {
  description = "Rerank model id."
  type        = string
  default     = "cohere.rerank-v3-5:0"
}

variable "concierge_runtime_arn" {
  description = "Concierge Runtime ARN (AGENTCORE_RUNTIME_ARN)."
  type        = string
  default     = ""
}

variable "workflow_runtime_arn" {
  description = "Workflow Runtime ARN (AGENTCORE_WORKFLOW_RUNTIME_ARN)."
  type        = string
  default     = ""
}

variable "gateway_url" {
  description = "Gateway URL (AGENTCORE_GATEWAY_URL)."
  type        = string
  default     = ""
}

variable "auth_mode" {
  description = "MERIDIAN_AGENTCORE_AUTH passed through to the backend container."
  type        = string
  default     = "iam"
}

variable "budget_ceiling_cents" {
  description = "Whole-trip default budget ceiling in cents."
  type        = number
  default     = 400000
}

variable "create_backend" {
  description = "Create the ECS Express Mode backend service (one task, one load balancer). False by default."
  type        = bool
  default     = false
}

variable "backend_image_uri" {
  description = "ECR image URI of the backend container (built from meridian/Dockerfile). Required when create_backend is true."
  type        = string
  default     = ""
}

variable "backend_url" {
  description = "Existing backend URL (e.g. an App Runner service) used as the CloudFront /api origin when create_backend is false."
  type        = string
  default     = ""
}

variable "frontend_dist_dir" {
  description = "Local directory holding the built Vite bundle (meridian/frontend dist/). When set, the applying machine syncs it into the bucket with aws s3 sync."
  type        = string
  default     = ""
}

variable "domain_aliases" {
  description = "Optional CloudFront aliases (CNAMEs). Requires acm_certificate_arn in the Region."
  type        = list(string)
  default     = []
}

variable "acm_certificate_arn" {
  description = "ACM certificate for the aliases (must include them as SANs)."
  type        = string
  default     = null
}

variable "price_class" {
  description = "CloudFront price class. PriceClass_100 covers North America and Europe."
  type        = string
  default     = "PriceClass_100"
}

variable "cloudfront_log_retention_days" {
  description = "Log group retention for the CloudFront access logs group (0 disables the group)."
  type        = number
  default     = 30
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