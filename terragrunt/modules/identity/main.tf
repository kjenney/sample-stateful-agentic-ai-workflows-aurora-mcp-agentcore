# ---------------------------------------------------------------------------
# Meridian identity: one Cognito user pool, one single-page-app client, the
# hosted UI domain and the pre-token-generation trigger that puts the bound
# traveler_id into the access token.
#
# Mirrors meridian/infra/lib/meridian-identity-stack.ts:
#   - pool "meridian-travelers", Essentials plan, sign-up closed (users are
#     created by scripts/seed_cognito_users.py), email sign-in, 14-char
#     password policy, MFA off, no account recovery
#   - client "meridian-web": no secret, USER_PASSWORD_AUTH + ADMIN_USER_PASSWORD_AUTH,
#     OAuth authorization code grant, 1h access/id tokens, 1d refresh token,
#     token revocation, prevent user existence errors
#   - the trigger Lambda (repo source, zipped as-is) reads traveler_identity_bindings
#     through the meridian_identity login's secret and refuses a user with no binding
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

locals {
  # Default to the repo's own trigger source; override with trigger_source_file.
  trigger_source_file = var.trigger_source_file != "" ? var.trigger_source_file : "${path.module}/../../meridian/infra/functions/pre_token_generation/pre_token_generation.py"
}

# The meridian_identity login's managed policy, created by
# scripts/provision_service_logins.py --login identity. Attached when the
# secret (and therefore the policy) exists.
data "aws_iam_policy" "identity_access" {
  count = var.identity_secret_arn != "" ? 1 : 0
  name  = "MeridianIdentityAuroraAccess"
}

resource "aws_iam_role" "pre_token" {
  name               = "${var.name_prefix}-cognito-pre-token"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json

  tags = {
    Name = "${var.name_prefix}-cognito-pre-token"
  }
}

resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.pre_token.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "identity_access" {
  count      = var.identity_secret_arn != "" ? 1 : 0
  role       = aws_iam_role.pre_token.name
  policy_arn = data.aws_iam_policy.identity_access[0].arn
}

data "archive_file" "pre_token" {
  type        = "zip"
  source_file = local.trigger_source_file
  output_path = "${path.module}/.cache/pre_token_generation.zip"
}

resource "aws_cloudwatch_log_group" "pre_token" {
  name              = "/aws/lambda/${var.name_prefix}-meridian-pre-token"
  retention_in_days = 30

  tags = {
    Name = "${var.name_prefix}-meridian-pre-token"
  }
}

resource "aws_lambda_function" "pre_token" {
  function_name    = "${var.name_prefix}-meridian-pre-token"
  description      = "Adds the bound traveler_id to the Cognito access token; refuses a user with no binding"
  role             = aws_iam_role.pre_token.arn
  handler          = "pre_token_generation.lambda_handler"
  runtime          = "python3.13"
  filename         = data.archive_file.pre_token.output_path
  source_code_hash = data.archive_file.pre_token.output_base64sha256
  timeout          = 4
  memory_size      = 256

  environment {
    variables = {
      AURORA_CLUSTER_ARN = var.cluster_arn
      AURORA_SECRET_ARN  = var.identity_secret_arn
      AURORA_DATABASE    = var.database
    }
  }

  depends_on = [aws_cloudwatch_log_group.pre_token]

  tags = {
    Name = "${var.name_prefix}-meridian-pre-token"
  }
}

resource "aws_cognito_user_pool" "main" {
  name = "meridian-travelers"
  # Essentials plan: the sample's tier.
  user_pool_tier = "ESSENTIALS"

  # Sign-up is closed: people are created by scripts/seed_cognito_users.py.
  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  username_attributes = ["email"]

  # Email is the username: required, immutable, sign-in is by email.
  schema {
    name                = "email"
    attribute_data_type = "String"
    required            = true
    mutable             = false
  }

  username_configuration {
    case_sensitive = false
  }

  auto_verified_attributes = ["email"]

  password_policy {
    minimum_length    = 14
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = true
  }

  mfa_configuration = "OFF"

  lambda_config {
    pre_token_generation = aws_lambda_function.pre_token.arn
  }

  tags = {
    Name = "meridian-travelers"
  }
}

resource "aws_cognito_user_pool_domain" "main" {
  domain       = var.domain_prefix
  user_pool_id = aws_cognito_user_pool.main.id
}

resource "aws_cognito_user_pool_client" "web" {
  name         = "meridian-web"
  user_pool_id = aws_cognito_user_pool.main.id

  generate_secret = false

  # ADMIN_USER_PASSWORD_AUTH is a server-side flow: only a caller with IAM
  # permission can use it, never a browser. USER_PASSWORD_AUTH backs the
  # inline sign-in form, which calls Cognito directly over HTTPS.
  explicit_auth_flows = [
    "ALLOW_ADMIN_USER_PASSWORD_AUTH",
    "ALLOW_USER_PASSWORD_AUTH",
  ]

  allowed_oauth_flows                  = ["code"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_scopes                 = ["openid", "email", "profile"]
  callback_urls                        = var.callback_urls
  logout_urls                          = var.logout_urls

  # The access token lasts one hour and carries traveler_id, copied from
  # traveler_identity_bindings by the pre-token-generation trigger.
  access_token_validity  = 60
  id_token_validity      = 60
  refresh_token_validity = 1

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }

  enable_token_revocation      = true
  prevent_user_existence_errors = "ENABLED"
}