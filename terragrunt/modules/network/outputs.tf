output "vpc_id" {
  description = "ID of the Meridian VPC."
  value       = aws_vpc.main.id
}

output "subnet_ids" {
  description = "The two private subnet IDs, in different Availability Zones."
  value       = aws_subnet.private[*].id
}

output "subnet_azs" {
  description = "Availability Zone of each subnet, in subnet_ids order. The Aurora reader's zone must be one of these and must offer db.serverless."
  value       = local.azs
}

output "vpc_cidr" {
  description = "CIDR block of the Meridian VPC."
  value       = aws_vpc.main.cidr_block
}