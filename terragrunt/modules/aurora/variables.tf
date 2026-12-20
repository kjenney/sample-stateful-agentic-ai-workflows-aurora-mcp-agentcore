variable "vpc_id" {
  description = "VPC the Aurora cluster lives in (the network unit's VPC)."
  type        = string
}

variable "subnet_ids" {
  description = "Two distinct subnet IDs in different Availability Zones."
  type        = list(string)

  validation {
    condition     = length(distinct(var.subnet_ids)) >= 2
    error_message = "Two distinct subnet IDs are required."
  }
}

variable "engine_version" {
  description = "Aurora PostgreSQL 18 version (the CDK template verifies a 18.x version)."
  type        = string
  default     = "18.6"

  validation {
    condition     = can(regex("^18\\.\\d+$", var.engine_version))
    error_message = "This template requires a verified Aurora PostgreSQL 18 version."
  }
}

variable "reader_availability_zone" {
  description = "The failover reader's zone. Empty picks the first subnet's zone. On a first deployment read the writer's zone back afterwards and change this if they match (README: place the reader)."
  type        = string
  default     = ""
}

variable "min_capacity" {
  description = "Serverless v2 minimum ACUs. The 1 ACU floor lifts the 2,000 max_connections cap."
  type        = number
  default     = 1
}

variable "max_capacity" {
  description = "Serverless v2 maximum ACUs."
  type        = number
  default     = 16
}

variable "database_name" {
  description = "Initial database name."
  type        = string
  default     = "meridian"
}

variable "master_username" {
  description = "Master username (schema administration only; it bypasses RLS)."
  type        = string
  default     = "meridian_admin"
}

variable "backup_retention_days" {
  description = "Automated backup retention in days."
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Cluster deletion protection. Turn off (and re-apply) before terraform destroy."
  type        = bool
  default     = true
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