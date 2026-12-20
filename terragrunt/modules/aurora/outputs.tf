output "cluster_arn" {
  description = "AURORA_CLUSTER_ARN for meridian/.env."
  value       = aws_rds_cluster.main.arn
}

output "cluster_identifier" {
  description = "AURORA_CLUSTER_IDENTIFIER for meridian/.env."
  value       = aws_rds_cluster.main.cluster_identifier
}

output "cluster_endpoint" {
  description = "Cluster (writer) endpoint host. The Data API reaches only the writer."
  value       = aws_rds_cluster.main.endpoint
}

output "reader_endpoint" {
  description = "Cluster reader endpoint host."
  value       = aws_rds_cluster.main.reader_endpoint
}

output "port" {
  description = "AURORA_PORT for meridian/.env."
  value       = aws_rds_cluster.main.port
}

output "database_name" {
  description = "AURORA_DATABASE for meridian/.env."
  value       = aws_rds_cluster.main.database_name
}

output "master_user_secret_arn" {
  description = "AURORA_SECRET_ARN for meridian/.env - the RDS-managed master secret. Admin-only: never launch application traffic with it."
  value       = aws_rds_cluster.main.master_user_secret[0].secret_arn
}

output "master_user_secret_kms_key_id" {
  description = "KMS key protecting the master secret."
  value       = aws_rds_cluster.main.master_user_secret[0].kms_key_id
}

output "writer_instance_id" {
  description = "DB instance identifier of the writer."
  value       = aws_rds_cluster_instance.writer.id
}

output "reader_instance_id" {
  description = "DB instance identifier of the failover reader."
  value       = aws_rds_cluster_instance.reader.id
}

output "subnet_azs" {
  description = "Availability Zones of the cluster's subnets; the reader's zone must be one of these."
  value       = var.subnet_ids
}