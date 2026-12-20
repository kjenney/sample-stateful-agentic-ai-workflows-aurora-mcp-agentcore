# ---------------------------------------------------------------------------
# Meridian web (optional hosted app): the React frontend in S3 behind
# CloudFront, with /api/* routed to a backend container.
#
# Mirrors meridian/infra/lib/meridian-web-stack.ts (S3 + CloudFront + OAC +
# the CSP) and meridian-web-express-stack.ts (ECS Express Mode: one task,
# one load balancer, 1-4 tasks, 1 vCPU / 2 GB, scale on 60% average CPU).
#
# The backend image is built from meridian/Dockerfile; set backend_image_uri
# (ECR) and create_backend = true, or point backend_url at an existing
# App Runner service. Hosting is optional: the local app uses the same AWS
# data and agent services.
# ---------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

# The meridian_backend service login's secret, created by
# scripts/provision_service_logins.py --login backend.
data "aws_secretsmanager_secret" "backend" {
  count = var.create_backend && var.backend_secret_arn == "" ? 1 : 0
  name  = "meridian/aurora/backend-login"
}

locals {
  account   = data.aws_caller_identity.current.account_id
  partition = data.aws_partition.current.partition

  backend_secret_arn = var.backend_secret_arn != "" ? var.backend_secret_arn : try(data.aws_secretsmanager_secret.backend[0].arn, "")

  has_backend = var.create_backend || var.backend_url != ""

  # Content security policy (contentSecurityPolicy() in meridian-web-stack.ts).
  # A signed-in build adds the Cognito hosted UI and the regional Cognito API
  # to connect-src.
  csp = join("; ", concat(
    [
      "default-src 'self'",
      "script-src 'self'",
      "style-src 'self' 'unsafe-inline'",
      "img-src 'self' data: https:",
      "font-src 'self'",
      "connect-src ${join(" ", concat(["'self'"], var.cognito_host != "" ? ["https://${var.cognito_host}", "https://cognito-idp.${var.aws_region}.amazonaws.com"] : []))}",
      "object-src 'none'",
      "base-uri 'self'",
      "frame-ancestors 'none'",
      "form-action 'self'",
    ],
  ))

  backend_env = {
    AURORA_CLUSTER_ARN                   = var.cluster_arn
    AURORA_DATABASE                      = var.database
    AURORA_SECRET_ARN                    = local.backend_secret_arn
    BEDROCK_MODEL_ID                     = var.bedrock_model_id
    BEDROCK_REGION                       = var.aws_region
    EMBEDDING_MODEL                      = var.embedding_model
    EMBEDDING_DIMENSION                  = "1024"
    RERANK_MODEL                         = var.rerank_model
    AGENTCORE_REGION                     = var.aws_region
    AGENTCORE_RUNTIME_ARN                = var.concierge_runtime_arn
    AGENTCORE_WORKFLOW_RUNTIME_ARN       = var.workflow_runtime_arn
    AGENTCORE_GATEWAY_URL                = var.gateway_url
    MERIDIAN_AGENTCORE_AUTH              = var.auth_mode
    MERIDIAN_DEFAULT_BUDGET_CEILING_CENTS = tostring(var.budget_ceiling_cents)
  }
}

# ---------------------------------------------------------------------------
# Frontend bucket + CloudFront
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "frontend" {
  bucket_prefix = "${var.name_prefix}-meridian-web-"

  tags = {
    Name = "${var.name_prefix}-meridian-web"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "frontend" {
  bucket                  = aws_s3_bucket.frontend.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_cloudfront_origin_access_control" "frontend" {
  name                              = "${var.name_prefix}-meridian-web-oac"
  description                       = "CloudFront reads the Meridian frontend bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_s3_bucket_policy" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudFrontRead"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.frontend.arn}/*"
        Condition = {
          StringEquals = {
            "AWS:SourceArn" = "arn:${local.partition}:cloudfront::${local.account}:distribution/${aws_cloudfront_distribution.main.id}"
          }
        }
      },
    ]
  })
}

resource "aws_cloudwatch_log_group" "cloudfront" {
  count             = var.cloudfront_log_retention_days > 0 ? 1 : 0
  name              = "aws/cloudfront/${var.name_prefix}-meridian-web"
  retention_in_days = var.cloudfront_log_retention_days

  tags = {
    Name = "${var.name_prefix}-meridian-web"
  }
}

resource "aws_cloudfront_response_headers_policy" "csp" {
  name = "${var.name_prefix}-meridian-web-csp"

  security_headers_config {
    content_security_policy {
      content_security_policy = local.csp
      override                = true
    }
    frame_options {
      frame_option = "DENY"
      override     = true
    }
    content_type_options {
      override = true
    }
    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }
    strict_transport_security {
      access_control_max_age_sec = 63072000
      include_subdomains         = true
      preload                    = false
      override                   = true
    }
  }
}

resource "aws_cloudfront_distribution" "main" {
  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"
  price_class         = var.price_class
  comment             = "Meridian showcase (frontend)"

  aliases = var.domain_aliases

  origin {
    origin_id                = "s3-frontend"
    domain_name              = aws_s3_bucket.frontend.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend.id
  }

  dynamic "origin" {
    for_each = var.create_backend ? [1] : []
    content {
      origin_id                = "ecs-express-backend"
      domain_name              = try(aws_ecs_express_gateway_service.backend[0].ingress_paths[0].endpoint, "")
      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  dynamic "origin" {
    for_each = (!var.create_backend && var.backend_url != "") ? [1] : []
    content {
      origin_id                = "existing-backend"
      domain_name              = trimprefix(trimprefix(var.backend_url, "https://"), "http://")
      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  default_cache_behavior {
    target_origin_id           = "s3-frontend"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD", "OPTIONS"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    response_headers_policy_id = aws_cloudfront_response_headers_policy.csp.id

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }
  }

  # The SPA fallback: unknown paths serve the app shell.
  dynamic "custom_error_response" {
    for_each = [403, 404]
    content {
      error_code            = custom_error_response.value
      response_code         = 200
      response_page_path    = "/index.html"
      error_caching_min_ttl = 10
    }
  }

  # /api/* goes to the backend container.
  dynamic "ordered_cache_behavior" {
    for_each = local.has_backend ? [1] : []
    content {
      path_pattern             = "/api/*"
      target_origin_id         = var.create_backend ? "ecs-express-backend" : "existing-backend"
      viewer_protocol_policy   = "redirect-to-https"
      allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods           = ["GET", "HEAD"]
      compress                 = true
      response_headers_policy_id = aws_cloudfront_response_headers_policy.csp.id

      forwarded_values {
        query_string            = true
        headers                 = ["Authorization", "Content-Type", "Origin", "Accept"]
        cookies { forward = "none" }
      }
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = length(var.domain_aliases) == 0
    acm_certificate_arn            = length(var.domain_aliases) > 0 ? var.acm_certificate_arn : null
    minimum_protocol_version       = "TLSv1.2_2021"
    ssl_support_method             = length(var.domain_aliases) > 0 ? "sni-only" : null
  }

  tags = {
    Name = "${var.name_prefix}-meridian-web"
  }
}

# ---------------------------------------------------------------------------
# Optional backend on ECS Express Mode (the path for accounts that cannot use
# App Runner, which stopped accepting new customers on 30 April 2026).
# ---------------------------------------------------------------------------

data "aws_vpc" "default" {
  count       = var.create_backend ? 1 : 0
  default     = true
}

data "aws_subnets" "default_public" {
  count = var.create_backend ? 1 : 0
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default[0].id]
  }
  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

# Trust relationships (mirrors meridian-web-express-roles-stack.ts): the task
# and execution roles are assumed by ecs-tasks.amazonaws.com, the
# infrastructure role by ecs.amazonaws.com.
data "aws_iam_policy_document" "express_assume" {
  count = var.create_backend ? 1 : 0
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account]
    }
  }
}

data "aws_iam_policy_document" "express_infra_assume" {
  count = var.create_backend ? 1 : 0
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "express_execution" {
  count              = var.create_backend ? 1 : 0
  name               = "${var.name_prefix}-web-express-exec"
  description        = "Meridian backend on ECS Express Mode: pull the image, write logs"
  assume_role_policy = data.aws_iam_policy_document.express_assume[0].json
}

resource "aws_iam_role_policy_attachment" "express_execution_managed" {
  count      = var.create_backend ? 1 : 0
  role       = aws_iam_role.express_execution[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role" "express_infrastructure" {
  count              = var.create_backend ? 1 : 0
  name               = "${var.name_prefix}-web-express-infra"
  description        = "Meridian backend on ECS Express Mode: lets ECS manage the load balancer, security groups and scaling"
  assume_role_policy = data.aws_iam_policy_document.express_infra_assume[0].json
}

resource "aws_iam_role_policy_attachment" "express_infrastructure" {
  count      = var.create_backend ? 1 : 0
  role       = aws_iam_role.express_infrastructure[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AmazonECSInfrastructureRoleforExpressGatewayServices"
}

resource "aws_iam_role" "express_task" {
  count              = var.create_backend ? 1 : 0
  name               = "${var.name_prefix}-web-express-task"
  description        = "Meridian backend on ECS Express Mode: Bedrock, Aurora Data API, the AgentCore Runtimes"
  assume_role_policy = data.aws_iam_policy_document.express_assume[0].json
}

# The task reaches Aurora through the Data API with the backend service
# login's secret, calls Bedrock and invokes the AgentCore Runtimes and
# Gateway. Compare with meridian/infra/lib/meridian-web-backend-grants.ts.
data "aws_iam_policy_document" "express_task" {
  count = var.create_backend ? 1 : 0

  statement {
    sid     = "DataApiOnCluster"
    actions = ["rds-data:ExecuteStatement", "rds-data:BeginTransaction", "rds-data:CommitTransaction", "rds-data:RollbackTransaction"]
    resources = [var.cluster_arn]
  }

  statement {
    sid       = "ReadBackendSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [local.backend_secret_arn]
  }

  statement {
    sid     = "InvokeBedrock"
    actions = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = [
      "arn:${local.partition}:bedrock:${var.aws_region}:${local.account}:inference-profile/${var.bedrock_model_id}",
      "arn:${local.partition}:bedrock:${var.aws_region}::foundation-model/${var.embedding_model}",
      "arn:${local.partition}:bedrock:${var.aws_region}::foundation-model/${var.rerank_model}",
    ]
  }

  statement {
    sid     = "InvokeAgentCore"
    actions = ["bedrock-agentcore:InvokeAgentRuntime", "bedrock-agentcore:InvokeGateway"]
    resources = [
      var.concierge_runtime_arn, "${var.concierge_runtime_arn}*",
      var.workflow_runtime_arn, "${var.workflow_runtime_arn}*",
      "arn:${local.partition}:bedrock-agentcore:${var.aws_region}:${local.account}:gateway/*",
    ]
  }
}

resource "aws_iam_role_policy" "express_task" {
  count  = var.create_backend ? 1 : 0
  name   = "meridian-web-task"
  role   = aws_iam_role.express_task[0].id
  policy = data.aws_iam_policy_document.express_task[0].json
}

# Express Mode provisions the load balancer, target group and scaling itself;
# this security group is the one it attaches to the service.
resource "aws_security_group" "express" {
  count       = var.create_backend ? 1 : 0
  name        = "${var.name_prefix}-web-express"
  description = "Meridian backend on ECS Express Mode"
  vpc_id      = data.aws_vpc.default[0].id

  egress {
    description = "All outbound"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.name_prefix}-web-express"
  }
}

# One task (1 vCPU / 2 GB), one load balancer, 1-4 tasks, scale on 60% average
# CPU - the constants of meridian-web-express-stack.ts.
resource "aws_ecs_express_gateway_service" "backend" {
  count = var.create_backend ? 1 : 0

  service_name            = "${var.name_prefix}-web-express"
  execution_role_arn      = aws_iam_role.express_execution[0].arn
  infrastructure_role_arn = aws_iam_role.express_infrastructure[0].arn
  task_role_arn           = aws_iam_role.express_task[0].arn

  cpu    = "1024"
  memory = "2048"

  health_check_path = "/health"

  primary_container {
    image          = var.backend_image_uri
    container_port = 8000

    dynamic "environment" {
      for_each = local.backend_env
      content {
        name  = environment.key
        value = environment.value
      }
    }
  }

  scaling_target {
    auto_scaling_metric       = "AVERAGE_CPU"
    auto_scaling_target_value = 60
    max_task_count            = 4
    min_task_count            = 1
  }

  network_configuration {
    subnets         = data.aws_subnets.default_public[0].ids
    security_groups = [aws_security_group.express[0].id]
  }

  tags = {
    Name = "${var.name_prefix}-web-express"
  }
}

# ---------------------------------------------------------------------------
# Optional frontend sync: when frontend_dist_dir points at a built Vite
# bundle (npm run build in meridian/frontend), keep the bucket in sync.
# Runs `aws s3 sync` on the machine applying the stack.
# ---------------------------------------------------------------------------

resource "terraform_data" "frontend_sync" {
  count = var.frontend_dist_dir != "" ? 1 : 0

  input = var.frontend_dist_dir

  provisioner "local-exec" {
    command = "aws s3 sync ${var.frontend_dist_dir} s3://${aws_s3_bucket.frontend.id}/ --delete"
  }

  depends_on = [aws_s3_bucket_policy.frontend]
}