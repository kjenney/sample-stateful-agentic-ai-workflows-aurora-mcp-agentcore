output "user_pool_id" {
  description = "Cognito user pool ID."
  value       = aws_cognito_user_pool.main.id
}

output "app_client_id" {
  description = "The meridian-web single-page-app client ID."
  value       = aws_cognito_user_pool_client.web.id
}

output "hosted_ui_domain" {
  description = "Cognito hosted UI domain (https://<prefix>.auth.<region>.amazoncognito.com)."
  value       = "${var.domain_prefix}.auth.${var.aws_region}.amazoncognito.com"
}

output "issuer" {
  description = "JWT issuer for backend verification."
  value       = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.main.id}"
}

output "discovery_url" {
  description = "OIDC discovery URL for the Runtime and Gateway JWT authorizers."
  value       = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.main.id}/.well-known/openid-configuration"
}

output "trigger_lambda_arn" {
  description = "Pre-token-generation Lambda ARN."
  value       = aws_lambda_function.pre_token.arn
}