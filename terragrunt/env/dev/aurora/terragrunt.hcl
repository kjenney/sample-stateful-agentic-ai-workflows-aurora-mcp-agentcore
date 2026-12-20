include "root" {
  path = "../../../terragrunt.hcl"
}

locals {
  env = read_terragrunt_config("../terragrunt.hcl").locals
}

dependency "network" {
  config_path = "../network"

  mock_outputs = {
    vpc_id     = "vpc-0000000000000000"
    subnet_ids = ["subnet-0000000000000001", "subnet-0000000000000002"]
  }
  mock_outputs_merge_strategy_with_state = "shallow"
}

terraform {
  source = "../../../modules/aurora"
}

inputs = {
  name_prefix              = local.env.name_prefix
  environment              = local.env.environment
  aws_region               = local.env.aws_region
  vpc_id                   = dependency.network.outputs.vpc_id
  subnet_ids               = dependency.network.outputs.subnet_ids
  engine_version           = local.env.aurora_engine_version
  reader_availability_zone = local.env.aurora_reader_az
  min_capacity             = local.env.aurora_min_acu
  max_capacity             = local.env.aurora_max_acu
}