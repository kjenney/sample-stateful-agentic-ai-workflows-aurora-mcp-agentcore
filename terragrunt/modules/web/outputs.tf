output "frontend_bucket" {
  description = "Frontend bucket name. Upload the built Vite bundle here (or set frontend_dist_dir)."
  value       = aws_s3_bucket.frontend.id
}

output "distribution_id" {
  description = "CloudFront distribution ID."
  value       = aws_cloudfront_distribution.main.id
}

output "distribution_domain" {
  description = "CloudFront domain name."
  value       = aws_cloudfront_distribution.main.domain_name
}

output "backend_service_name" {
  description = "ECS Express Mode service name (empty when create_backend is false)."
  value       = try(aws_ecs_express_gateway_service.backend[0].service_name, "")
}

output "backend_service_arn" {
  description = "ECS Express Mode service ARN (empty when create_backend is false)."
  value       = try(aws_ecs_express_gateway_service.backend[0].service_arn, "")
}

output "backend_endpoint" {
  description = "ECS Express Mode service endpoint hostname (empty when create_backend is false)."
  value       = try(aws_ecs_express_gateway_service.backend[0].ingress_paths[0].endpoint, "")
}