include "root" {
  path = "../../../terragrunt.hcl"
}

locals {
  env = read_terragrunt_config("../terragrunt.hcl").locals
}

terraform {
  source = "../../../modules/network"
}

inputs = {
  name_prefix        = local.env.name_prefix
  environment        = local.env.environment
  aws_region         = local.env.aws_region
  vpc_cidr           = local.env.vpc_cidr
  enable_nat_gateway = local.env.enable_nat_gateway
}