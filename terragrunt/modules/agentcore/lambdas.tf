# ---------------------------------------------------------------------------
# Meridian tool Lambdas behind the Gateway.
#
#   - meridian-catalog-tools (runbook step 2): reads the catalog and nothing
#     else, as the meridian_catalog login. Single-file repo source; the zip is
#     built from meridian_agentcore/agentcore/gateway_targets/meridian_catalog.
#   - the holds Lambda (the MeridianHolds target's compute in the template):
#     places, confirms and releases holds through bounded SQL functions. It
#     reads its cluster/secret/database references from SSM parameters under
#     /meridian/aurora/* (scripts/publish_gateway_parameters.py writes them).
# ---------------------------------------------------------------------------

# --- catalog Lambda ---------------------------------------------------------

locals {
  catalog_function_dir = var.catalog_function_dir != "" ? var.catalog_function_dir : "${path.module}/../../meridian/meridian_agentcore/agentcore/gateway_targets/meridian_catalog"
  holds_function_dir   = var.holds_function_dir != "" ? var.holds_function_dir : "${path.module}/../../meridian/meridian_agentcore/agentcore/gateway_targets/meridian_holds"
}

data "archive_file" "catalog_tools" {
  type        = "zip"
  source_file = "${local.catalog_function_dir}/lambda_function.py"
  output_path = "${path.module}/.cache/meridian-catalog-tools.zip"
}

data "aws_iam_policy_document" "catalog_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# MeridianCatalogAuroraAccess: the Data API on the cluster and the catalog
# login's secret alone, created by scripts/provision_service_logins.py
# --login catalog. Attached when the catalog secret exists.
data "aws_iam_policy" "catalog_access" {
  count = var.catalog_secret_arn != "" ? 1 : 0
  name  = "MeridianCatalogAuroraAccess"
}

resource "aws_iam_role" "catalog_tools" {
  name               = "${var.name_prefix}-catalog-tools"
  assume_role_policy = data.aws_iam_policy_document.catalog_assume.json

  tags = {
    Name = "${var.name_prefix}-catalog-tools"
  }
}

resource "aws_iam_role_policy_attachment" "catalog_basic_execution" {
  role       = aws_iam_role.catalog_tools.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "catalog_access" {
  count      = var.catalog_secret_arn != "" ? 1 : 0
  role       = aws_iam_role.catalog_tools.name
  policy_arn = data.aws_iam_policy.catalog_access[0].arn
}

# The inline policy that allows bedrock:InvokeModel and nothing else (the
# embeddings and rerank the hybrid search calls).
data "aws_iam_policy_document" "catalog_bedrock" {
  statement {
    sid     = "InvokeEmbeddingAndRerank"
    actions = ["bedrock:InvokeModel"]

    resources = [
      "arn:${local.partition}:bedrock:${var.aws_region}::foundation-model/${var.embedding_model}",
      "arn:${local.partition}:bedrock:${var.aws_region}::foundation-model/${var.rerank_model}",
    ]
  }
}

resource "aws_iam_role_policy" "catalog_bedrock" {
  name   = "meridian-catalog-tools"
  role   = aws_iam_role.catalog_tools.id
  policy = data.aws_iam_policy_document.catalog_bedrock.json
}

resource "aws_lambda_function" "catalog_tools" {
  function_name    = var.catalog_function_name
  description      = "Meridian catalog tools: search, compare, price range, inventory, currency and hybrid search over Aurora"
  role             = aws_iam_role.catalog_tools.arn
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.13"
  filename         = data.archive_file.catalog_tools.output_path
  source_code_hash = data.archive_file.catalog_tools.output_base64sha256
  timeout          = 30
  memory_size      = 512

  environment {
    variables = {
      AURORA_CLUSTER_ARN = var.cluster_arn
      # The catalog login's secret, never the master and never the gateway's.
      AURORA_SECRET_ARN  = var.catalog_secret_arn
      AURORA_DATABASE    = var.database
    }
  }

  tags = {
    Name = var.catalog_function_name
  }
}

# --- holds Lambda -----------------------------------------------------------

data "archive_file" "holds_tools" {
  type        = "zip"
  source_file = "${local.holds_function_dir}/lambda_function.py"
  output_path = "${path.module}/.cache/meridian-holds-tools.zip"
}

data "aws_iam_policy_document" "holds_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "holds_tools" {
  name               = "${var.name_prefix}-holds-tools"
  assume_role_policy = data.aws_iam_policy_document.holds_assume.json

  tags = {
    Name = "${var.name_prefix}-holds-tools"
  }
}

resource "aws_iam_role_policy_attachment" "holds_basic_execution" {
  role       = aws_iam_role.holds_tools.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# The template's iamPolicy for the MeridianHolds compute: the SSM parameters
# under /meridian/aurora/*, the Data API on the cluster, and the gateway
# login's secret alone.
data "aws_iam_policy_document" "holds" {
  statement {
    sid       = "ReadGatewayParameters"
    actions   = ["ssm:GetParameters"]
    resources = ["arn:${local.partition}:ssm:${var.aws_region}:${local.account}:parameter/meridian/aurora/*"]
  }

  statement {
    sid = "DataApiOnCluster"
    actions = [
      "rds-data:ExecuteStatement",
      "rds-data:BeginTransaction",
      "rds-data:CommitTransaction",
      "rds-data:RollbackTransaction",
    ]
    resources = [var.cluster_arn]
  }

  statement {
    sid       = "ReadGatewaySecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [local.gateway_secret_arn]
  }
}

resource "aws_iam_role_policy" "holds" {
  name   = "meridian-holds"
  role   = aws_iam_role.holds_tools.id
  policy = data.aws_iam_policy_document.holds.json
}

resource "aws_lambda_function" "holds_tools" {
  function_name    = "${var.name_prefix}-meridian-holds-tools"
  description      = "Meridian holds tools: courtesy holds, confirmations and releases through bounded SQL functions"
  role             = aws_iam_role.holds_tools.arn
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.13"
  filename         = data.archive_file.holds_tools.output_path
  source_code_hash = data.archive_file.holds_tools.output_base64sha256
  timeout          = 30
  memory_size      = 512

  # hold-budget.ts: the CLI's Lambda compute schema has no environment field;
  # the CDK stack binds the identity mode and fallback budget here.
  environment {
    variables = {
      MERIDIAN_AGENTCORE_AUTH                 = var.auth_mode
      MERIDIAN_DEFAULT_BUDGET_CEILING_CENTS   = tostring(var.budget_ceiling_cents)
    }
  }

  tags = {
    Name = "${var.name_prefix}-meridian-holds-tools"
  }
}