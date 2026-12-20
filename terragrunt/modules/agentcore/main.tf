# ---------------------------------------------------------------------------
# Meridian AgentCore: the two agent Runtimes (Concierge, Workflow), their
# execution roles with exact Bedrock model grants, the session Memory, and the
# S3 bucket that holds Runtime code artifacts.
#
# Mirrors meridian_agentcore/agentcore/agentcore.template.json plus the CDK
# corrections in meridian_agentcore/agentcore/cdk/lib:
#   - model-access.ts: the Concierge reaches its chat model only through its
#     global inference profile (the three documented statements); the Workflow
#     Runtime invokes the embedding and rerank models by their in-Region ids
#   - hold-budget.ts: both Runtimes carry the auth mode and the budget ceiling
#
# Runtime code: the AgentCore CLI normally packages and uploads it. Here the
# artifact is an S3 object you upload before applying (see the README), or an
# ECR image when you set the container URIs.
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

# Service-login secrets, created by scripts/provision_service_logins.py and
# scripts/provision_workflow_login.py. When the ARNs are not passed in, look
# each one up by its deterministic name (the scripts are idempotent, so the
# names are stable).
data "aws_secretsmanager_secret" "gateway" {
  count = var.gateway_secret_arn == "" ? 1 : 0
  name  = "meridian/aurora/gateway-login"
}

data "aws_secretsmanager_secret" "workflow" {
  count = var.workflow_secret_arn == "" ? 1 : 0
  name  = "meridian/aurora/workflow-login"
}

data "aws_secretsmanager_secret" "catalog" {
  count = var.catalog_secret_arn == "" ? 1 : 0
  name  = "meridian/aurora/catalog-login"
}

locals {
  gateway_secret_arn  = var.gateway_secret_arn != "" ? var.gateway_secret_arn : try(data.aws_secretsmanager_secret.gateway[0].arn, "")
  workflow_secret_arn = var.workflow_secret_arn != "" ? var.workflow_secret_arn : try(data.aws_secretsmanager_secret.workflow[0].arn, "")
  catalog_secret_arn  = var.catalog_secret_arn != "" ? var.catalog_secret_arn : try(data.aws_secretsmanager_secret.catalog[0].arn, "")

  account  = data.aws_caller_identity.current.account_id
  partition = data.aws_partition.current.partition
  bedrock  = "arn:${local.partition}:bedrock"

  # The Concierge's chat model must be a global inference profile id.
  profile_id = var.bedrock_model_id
  model_id   = trimprefix(var.bedrock_model_id, "global.")
  profile_arn = "${local.bedrock}:${var.aws_region}:${local.account}:inference-profile/${local.profile_id}"

  concierge_bucket = var.runtime_artifact_bucket != "" ? var.runtime_artifact_bucket : aws_s3_bucket.runtime_artifacts[0].bucket
  workflow_bucket  = var.runtime_artifact_bucket != "" ? var.runtime_artifact_bucket : aws_s3_bucket.runtime_artifacts[0].bucket

  use_s3_code_concierge = var.concierge_container_uri == ""
  use_s3_code_workflow  = var.workflow_container_uri == ""

  cognito_discovery_url = "https://cognito-idp.${var.aws_region}.amazonaws.com/${var.cognito_user_pool_id}/.well-known/openid-configuration"
}

# ---------------------------------------------------------------------------
# Runtime code artifact bucket
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "runtime_artifacts" {
  count         = var.runtime_artifact_bucket == "" ? 1 : 0
  bucket_prefix = "${var.name_prefix}-meridian-runtime-"

  tags = {
    Name = "${var.name_prefix}-meridian-runtime-artifacts"
  }
}

resource "aws_s3_bucket_versioning" "runtime_artifacts" {
  count  = var.runtime_artifact_bucket == "" ? 1 : 0
  bucket = aws_s3_bucket.runtime_artifacts[0].id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "runtime_artifacts" {
  count  = var.runtime_artifact_bucket == "" ? 1 : 0
  bucket = aws_s3_bucket.runtime_artifacts[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "runtime_artifacts" {
  count                   = var.runtime_artifact_bucket == "" ? 1 : 0
  bucket                  = aws_s3_bucket.runtime_artifacts[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------------------------------------------------------------------------
# Execution roles
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "runtime_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "concierge" {
  name               = "${var.name_prefix}-agentcore-concierge"
  assume_role_policy = data.aws_iam_policy_document.runtime_assume.json

  tags = {
    Name = "${var.name_prefix}-agentcore-concierge"
  }
}

resource "aws_iam_role" "workflow" {
  name               = "${var.name_prefix}-agentcore-workflow"
  assume_role_policy = data.aws_iam_policy_document.runtime_assume.json

  tags = {
    Name = "${var.name_prefix}-agentcore-workflow"
  }
}

# The three statements AWS documents for a model reached only through its
# global inference profile (model-access.ts: globalProfileStatements).
data "aws_iam_policy_document" "concierge_model_access" {
  statement {
    sid       = "InvokeViaGlobalProfile"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = [local.profile_arn]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  statement {
    sid       = "InvokeRegionalFoundationModelViaProfile"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["${local.bedrock}:${var.aws_region}::foundation-model/${local.model_id}"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }

    condition {
      test     = "StringEquals"
      variable = "bedrock:InferenceProfileArn"
      values   = [local.profile_arn]
    }
  }

  statement {
    sid       = "InvokeCrossRegionFoundationModelViaProfile"
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = ["${local.bedrock}:::foundation-model/${local.model_id}"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = ["unspecified"]
    }

    condition {
      test     = "StringEquals"
      variable = "bedrock:InferenceProfileArn"
      values   = [local.profile_arn]
    }
  }
}

resource "aws_iam_role_policy" "concierge_model_access" {
  name   = "bedrock-model-access"
  role   = aws_iam_role.concierge.id
  policy = data.aws_iam_policy_document.concierge_model_access.json
}

# The Workflow Runtime embeds queries and reranks results with the in-Region
# model ids (model-access.ts: inRegionModelStatement).
data "aws_iam_policy_document" "workflow_model_access" {
  statement {
    sid     = "InvokeRetrievalModels"
    actions = ["bedrock:InvokeModel"]

    resources = [
      "${local.bedrock}:${var.aws_region}::foundation-model/${var.embedding_model}",
      "${local.bedrock}:${var.aws_region}::foundation-model/${var.rerank_model}",
    ]
  }
}

resource "aws_iam_role_policy" "workflow_model_access" {
  name   = "bedrock-model-access"
  role   = aws_iam_role.workflow.id
  policy = data.aws_iam_policy_document.workflow_model_access.json
}

# Read the Runtime code artifacts back.
data "aws_iam_policy_document" "runtime_s3_read" {
  statement {
    sid       = "ReadRuntimeArtifacts"
    actions   = ["s3:GetObject*"]
    resources = ["arn:${local.partition}:s3:::${local.concierge_bucket}/*"]
  }
}

resource "aws_iam_role_policy" "concierge_s3_read" {
  name   = "runtime-artifacts-read"
  role   = aws_iam_role.concierge.id
  policy = data.aws_iam_policy_document.runtime_s3_read.json
}

resource "aws_iam_role_policy" "workflow_s3_read" {
  name   = "runtime-artifacts-read"
  role   = aws_iam_role.workflow.id
  policy = data.aws_iam_policy_document.runtime_s3_read.json
}

# MeridianWorkflowAuroraAccess: the Data API on the cluster and the workflow
# login's secret, created by scripts/provision_workflow_login.py. Attached when
# the workflow secret exists.
data "aws_iam_policy" "workflow_aurora_access" {
  count = var.workflow_secret_arn != "" ? 1 : 0
  name  = "MeridianWorkflowAuroraAccess"
}

resource "aws_iam_role_policy_attachment" "workflow_aurora_access" {
  count      = var.workflow_secret_arn != "" ? 1 : 0
  role       = aws_iam_role.workflow.name
  policy_arn = data.aws_iam_policy.workflow_aurora_access[0].arn
}

# ---------------------------------------------------------------------------
# Runtimes
# ---------------------------------------------------------------------------

resource "aws_bedrockagentcore_agent_runtime" "concierge" {
  agent_runtime_name = var.concierge_runtime_name
  description        = "Phase 4 concierge agent: Strands agent reached through the governed Gateway path"
  role_arn           = aws_iam_role.concierge.arn

  agent_runtime_artifact {
    dynamic "code_configuration" {
      for_each = local.use_s3_code_concierge ? [1] : []
      content {
        entry_point = ["main.py"]
        runtime     = "PYTHON_3_13"

        code {
          s3 {
            bucket = local.concierge_bucket
            prefix = var.concierge_artifact_key
          }
        }
      }
    }

    dynamic "container_configuration" {
      for_each = local.use_s3_code_concierge ? [] : [1]
      content {
        container_uri = var.concierge_container_uri
      }
    }
  }

  network_configuration {
    network_mode = "PUBLIC"
  }

  protocol_configuration {
    server_protocol = "HTTP"
  }

  platform_version = "V1"

  lifecycle_configuration {
    idle_runtime_session_timeout = 900
    max_lifetime                 = 28800
  }

  environment_variables = merge(
    {
      AGENT_OBSERVABILITY_ENABLED = "true"
      OTEL_PYTHON_DISTRO          = "aws_distro"
      OTEL_PYTHON_CONFIGURATOR    = "aws_configurator"
      OTEL_RESOURCE_ATTRIBUTES    = "service.name=meridian-concierge"
      MERIDIAN_AGENTCORE_AUTH     = var.auth_mode
      BEDROCK_MODEL_ID            = var.bedrock_model_id
      BEDROCK_MAX_TOKENS          = "16000"
      MERIDIAN_GATEWAY_ID         = aws_bedrockagentcore_gateway.main.gateway_id
      MERIDIAN_POLICY_ENGINE_ID   = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
      MERIDIAN_POLICY_MODE        = "ENFORCE"
      MERIDIAN_DEFAULT_BUDGET_CEILING_CENTS = tostring(var.budget_ceiling_cents)
    },
    var.extra_runtime_env,
  )

  # Signed-in mode: the Runtime verifies the traveler's Cognito access token
  # with its own JWT authorizer.
  dynamic "authorizer_configuration" {
    for_each = var.auth_mode == "jwt" ? [1] : []
    content {
      custom_jwt_authorizer {
        discovery_url    = local.cognito_discovery_url
        allowed_audience = [var.cognito_app_client_id]
        allowed_clients  = [var.cognito_app_client_id]
      }
    }
  }

  tags = {
    Name = var.concierge_runtime_name
  }
}

resource "aws_bedrockagentcore_agent_runtime" "workflow" {
  agent_runtime_name = var.workflow_runtime_name
  description        = "Phase 5 recovery workflow: Strands Graph with snapshots in Aurora"
  role_arn           = aws_iam_role.workflow.arn

  agent_runtime_artifact {
    dynamic "code_configuration" {
      for_each = local.use_s3_code_workflow ? [1] : []
      content {
        entry_point = ["main.py"]
        runtime     = "PYTHON_3_13"

        code {
          s3 {
            bucket = local.workflow_bucket
            prefix = var.workflow_artifact_key
          }
        }
      }
    }

    dynamic "container_configuration" {
      for_each = local.use_s3_code_workflow ? [] : [1]
      content {
        container_uri = var.workflow_container_uri
      }
    }
  }

  network_configuration {
    network_mode = "PUBLIC"
  }

  protocol_configuration {
    server_protocol = "HTTP"
  }

  platform_version = "V1"

  lifecycle_configuration {
    idle_runtime_session_timeout = 900
    max_lifetime                 = 3600
  }

  environment_variables = merge(
    {
      AGENT_OBSERVABILITY_ENABLED = "true"
      OTEL_PYTHON_DISTRO          = "aws_distro"
      OTEL_PYTHON_CONFIGURATOR    = "aws_configurator"
      OTEL_RESOURCE_ATTRIBUTES    = "service.name=meridian-workflow"
      MERIDIAN_AGENTCORE_AUTH     = var.auth_mode
      AURORA_CLUSTER_ARN          = var.cluster_arn
      AURORA_SECRET_ARN           = var.workflow_secret_arn
      AURORA_DATABASE             = var.database
      AGENTCORE_SKIP_CLI_SYNC     = "1"
      ENVIRONMENT                 = "production"
      RLS_APP_ROLE                = "meridian_app"
      MERIDIAN_GATEWAY_ID         = aws_bedrockagentcore_gateway.main.gateway_id
      MERIDIAN_POLICY_ENGINE_ID   = aws_bedrockagentcore_policy_engine.governance.policy_engine_id
      MERIDIAN_POLICY_MODE        = "ENFORCE"
      MERIDIAN_DEFAULT_BUDGET_CEILING_CENTS = tostring(var.budget_ceiling_cents)
    },
    var.extra_runtime_env,
  )

  dynamic "authorizer_configuration" {
    for_each = var.auth_mode == "jwt" ? [1] : []
    content {
      custom_jwt_authorizer {
        discovery_url    = local.cognito_discovery_url
        allowed_audience = [var.cognito_app_client_id]
        allowed_clients  = [var.cognito_app_client_id]
      }
    }
  }

  tags = {
    Name = var.workflow_runtime_name
  }
}

# ---------------------------------------------------------------------------
# Session memory (Concierge conversation context)
# ---------------------------------------------------------------------------

resource "aws_bedrockagentcore_memory" "session" {
  name                  = var.memory_name
  description           = "Concierge session context: saved traveler conversation memory"
  event_expiry_duration = 30
}

resource "aws_bedrockagentcore_memory_strategy" "semantic" {
  name                = "${var.name_prefix}-session-semantic"
  memory_id           = aws_bedrockagentcore_memory.session.id
  type                = "SEMANTIC"
  namespace_templates = ["/users/{actorId}/sessions/{sessionId}"]
}