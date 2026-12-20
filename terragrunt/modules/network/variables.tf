variable "vpc_cidr" {
  description = "CIDR block for the Meridian VPC."
  type        = string
  default     = "10.42.0.0/16"
}

variable "enable_nat_gateway" {
  description = "Create a single NAT gateway for private-subnet egress. Off by default: the Aurora Data API path needs no NAT."
  type        = bool
  default     = false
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