# ---------------------------------------------------------------------------
# Meridian Aurora: encrypted Aurora PostgreSQL 18 Serverless v2 cluster with
# the RDS Data API enabled, one private writer, one failover reader in another
# zone, TLS required, no inbound database port, seven-day backups, deletion
# protection and an RDS-managed master secret.
#
# Mirrors meridian/infra/lib/meridian-aurora-stack.ts:
#   - engine aurora-postgresql, engine_mode provisioned, serverless 1-16 ACU
#     (the 1 ACU floor lifts the 2,000 max_connections cap a 0/0.5 floor imposes)
#   - rds.force_ssl = 1, enableHttpEndpoint, postgresql log exports
#   - deletion protection; destroy takes a final snapshot
#   - the writer takes no zone property (RDS places it); the reader's zone is
#     named at deploy time - see the README, "First deployment: place the reader"
# ---------------------------------------------------------------------------

data "aws_subnet" "first" {
  id = var.subnet_ids[0]
}

locals {
  # "<name_prefix>-meridian" must match ^[a-z][a-z0-9-]{0,61}[a-z0-9]$ and contain no "--".
  cluster_identifier = "${var.name_prefix}-meridian"
  reader_az          = var.reader_availability_zone != "" ? var.reader_availability_zone : data.aws_subnet.first.availability_zone
}

resource "random_id" "final_snapshot" {
  byte_length = 4
}

resource "aws_db_subnet_group" "main" {
  name        = "${local.cluster_identifier}-subnets"
  description = "Meridian private Aurora instances"
  subnet_ids  = var.subnet_ids

  tags = {
    Name = "${local.cluster_identifier}-subnets"
  }
}

resource "aws_security_group" "aurora" {
  name        = "${local.cluster_identifier}-sg"
  description = "Meridian Aurora - Data API only, no inbound PostgreSQL"
  vpc_id      = var.vpc_id

  egress {
    description = "All outbound (mirrors the CloudFormation default egress rule)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${local.cluster_identifier}-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_rds_cluster_parameter_group" "main" {
  name        = "${local.cluster_identifier}-pg18"
  family      = "aurora-postgresql18"
  description = "Meridian PostgreSQL encrypted connections"

  parameter {
    name         = "rds.force_ssl"
    value        = "1"
    apply_method = "immediate"
  }

  tags = {
    Name = "${local.cluster_identifier}-pg18"
  }
}

resource "aws_rds_cluster" "main" {
  cluster_identifier = local.cluster_identifier

  engine         = "aurora-postgresql"
  engine_mode    = "provisioned"
  engine_version = var.engine_version

  database_name   = var.database_name
  master_username = var.master_username
  # No plaintext credential ever enters state: RDS manages the master password
  # in Secrets Manager and exports its ARN.
  manage_master_user_password = true

  storage_encrypted = true
  # Default KMS key: alias/aws/rds, same as the CDK template.

  deletion_protection     = var.deletion_protection
  backup_retention_period = var.backup_retention_days
  copy_tags_to_snapshot   = true

  # A minimum of 1 ACU lifts the 2,000 max_connections cap that 0 or 0.5 imposes.
  serverlessv2_scaling_configuration {
    min_capacity = var.min_capacity
    max_capacity = var.max_capacity
  }

  enable_http_endpoint          = true
  enabled_cloudwatch_logs_exports = ["postgresql"]

  db_subnet_group_name            = aws_db_subnet_group.main.name
  vpc_security_group_ids          = [aws_security_group.aurora.id]
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.main.name

  # Destroy takes a final snapshot, matching RemovalPolicy.SNAPSHOT on the CDK
  # cluster. The random suffix keeps the name unique across destroy cycles.
  final_snapshot_identifier = "${local.cluster_identifier}-final-${random_id.final_snapshot.hex}"
  skip_final_snapshot       = false

  lifecycle {
    # The suffix is only meaningful at create time; ignore later churn.
    ignore_changes = [final_snapshot_identifier]
  }

  tags = {
    Name = local.cluster_identifier
  }
}

# The writer's properties stay exactly as created: RDS places it, so it carries
# no zone property (adding one to an existing writer would replace it).
resource "aws_rds_cluster_instance" "writer" {
  identifier         = "${local.cluster_identifier}-writer"
  cluster_identifier = aws_rds_cluster.main.id

  engine                     = "aurora-postgresql"
  instance_class             = "db.serverless"
  publicly_accessible        = false
  auto_minor_version_upgrade = false

  tags = {
    Name = "${local.cluster_identifier}-writer"
  }
}

# The reader is a failover target in another zone. Tier 1 readers scale with
# the writer, so a failover lands on warm capacity. The Data API reaches only
# the writer, so this reader carries no application reads.
resource "aws_rds_cluster_instance" "reader" {
  identifier         = "${local.cluster_identifier}-reader"
  cluster_identifier = aws_rds_cluster.main.id

  engine                     = "aurora-postgresql"
  instance_class             = "db.serverless"
  publicly_accessible        = false
  auto_minor_version_upgrade = false
  availability_zone          = local.reader_az
  promotion_tier             = 1

  tags = {
    Name = "${local.cluster_identifier}-reader"
  }

  depends_on = [aws_rds_cluster_instance.writer]
}