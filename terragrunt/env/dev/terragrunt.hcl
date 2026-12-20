# ---------------------------------------------------------------------------
# Environment: dev
#
# Shared inputs for every unit in this environment. Units read these locals
# with read_terragrunt_config("../terragrunt.hcl"). Everything is overridable
# through environment variables so the same tree serves another account or
# Region without edits.
# ---------------------------------------------------------------------------

locals {
  environment = "dev"

  # Name prefix for every resource. Keep it lowercase; the Aurora cluster
  # identifier "<name_prefix>-meridian" must match ^[a-z][a-z0-9-]{0,61}[a-z0-9]$.
  name_prefix = get_env("MERIDIAN_NAME_PREFIX", "meridian")
  aws_region  = get_env("AWS_REGION", "us-east-1")

  # --- network unit -------------------------------------------------------
  vpc_cidr           = get_env("MERIDIAN_VPC_CIDR", "10.42.0.0/16")
  enable_nat_gateway = get_env("MERIDIAN_ENABLE_NAT", "false") == "true"

  # --- aurora unit ----------------------------------------------------------
  # The repo's CDK template pins Aurora PostgreSQL 18 with a verified version.
  aurora_engine_version = get_env("MERIDIAN_AURORA_ENGINE_VERSION", "18.6")
  # Reader failover zone. Empty picks the first subnet's zone; see the README
  # ("First deployment: place the reader") for the two-stage check against the
  # writer's zone.
  aurora_reader_az = get_env("MERIDIAN_AURORA_READER_AZ", "")
  aurora_min_acu   = tonumber(get_env("MERIDIAN_AURORA_MIN_ACU", "1"))
  aurora_max_acu   = tonumber(get_env("MERIDIAN_AURORA_MAX_ACU", "16"))

  # --- identity unit (Cognito, signed-in jwt mode) --------------------------
  # Domain prefix must not contain aws, amazon or cognito.
  cognito_domain_prefix = get_env("MERIDIAN_COGNITO_DOMAIN_PREFIX", "meridian-dev")
  cognito_callback_urls = split(
    ",",
    get_env("MERIDIAN_COGNITO_CALLBACK_URLS", "http://localhost:5173/showcase"),
  )
  cognito_logout_urls = split(
    ",",
    get_env("MERIDIAN_COGNITO_LOGOUT_URLS", "http://localhost:5173/showcase"),
  )
  # Secrets Manager ARN of the meridian_identity service login
  # (scripts/provision_service_logins.py --login identity). Empty lets the
  # module look up "meridian/aurora/identity-login" by name.
  identity_secret_arn = get_env("MERIDIAN_IDENTITY_SECRET_ARN", "")

  # --- agentcore unit -------------------------------------------------------
  # iam = trusted workload identity (local exploration); jwt = signed-in
  # traveler with Cognito, Cedar binding and service logins.
  agentcore_auth_mode = get_env("MERIDIAN_AGENTCORE_AUTH", "iam")
  # Must be a global inference profile id (global.<model>) for the Concierge.
  bedrock_model_id = get_env("MERIDIAN_BEDROCK_MODEL_ID", "global.anthropic.claude-sonnet-5-5")
  embedding_model  = get_env("MERIDIAN_EMBEDDING_MODEL", "cohere.embed-v4:0")
  rerank_model     = get_env("MERIDIAN_RERANK_MODEL", "cohere.rerank-v3-5:0")
  # Whole-trip default budget, in cents (backend/agents/budget.py DEFAULT_CENTS).
  budget_ceiling_cents = tonumber(get_env("MERIDIAN_DEFAULT_BUDGET_CEILING_CENTS", "400000"))
  # Service-login secrets created by scripts/provision_service_logins.py and
  # scripts/provision_workflow_login.py. Empty lets the module look each one
  # up by its deterministic name (meridian/aurora/<login>-login).
  gateway_secret_arn  = get_env("MERIDIAN_GATEWAY_SECRET_ARN", "")
  workflow_secret_arn = get_env("MERIDIAN_WORKFLOW_SECRET_ARN", "")
  catalog_secret_arn  = get_env("MERIDIAN_CATALOG_SECRET_ARN", "")

  # --- web unit (optional hosted app) ---------------------------------------
  web_create_backend = get_env("MERIDIAN_WEB_CREATE_BACKEND", "false") == "true"
  # ECR image URI of the backend container (meridian/Dockerfile).
  backend_image_uri = get_env("MERIDIAN_BACKEND_IMAGE_URI", "")
  # Existing backend URL (e.g. an App Runner service) used as the CloudFront
  # /api origin when create_backend is false.
  backend_url = get_env("MERIDIAN_BACKEND_URL", "")
  # Secrets Manager ARN of the meridian_backend service login. Empty lets the
  # module look up "meridian/aurora/backend-login" by name.
  backend_secret_arn = get_env("MERIDIAN_BACKEND_SECRET_ARN", "")
}