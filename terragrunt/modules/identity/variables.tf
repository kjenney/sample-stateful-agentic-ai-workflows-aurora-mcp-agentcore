variable "domain_prefix" {
  description = "Hosted UI domain prefix, unique in the Region: https://<prefix>.auth.<region>.amazoncognito.com. Must not contain aws, amazon or cognito."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$", var.domain_prefix)) && !can(regex("aws|amazon|cognito", var.domain_prefix))
    error_message = "domainPrefix must be lowercase letters, digits and hyphens, and must not contain aws, amazon or cognito."
  }
}

variable "callback_urls" {
  description = "Where the browser may be sent back after sign-in. HTTPS, or http on localhost."
  type        = list(string)
}

variable "logout_urls" {
  description = "Where the browser may be sent back after sign-out."
  type        = list(string)
  default     = []
}

variable "cluster_arn" {
  description = "Aurora cluster ARN the pre-token-generation trigger reads traveler bindings from."
  type        = string
}

variable "identity_secret_arn" {
  description = "The meridian_identity login's secret ARN (it can read traveler_identity_bindings and nothing else). Empty looks up meridian/aurora/identity-login by name at plan time."
  type        = string
  default     = ""
}

variable "database" {
  description = "Aurora database name."
  type        = string
  default     = "meridian"
}

variable "trigger_source_file" {
  description = "Path to the repo's pre_token_generation.py. Empty defaults to the repo source at meridian/infra/functions/pre_token_generation/."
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