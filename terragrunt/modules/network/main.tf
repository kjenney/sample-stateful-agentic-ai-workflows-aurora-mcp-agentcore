# ---------------------------------------------------------------------------
# Meridian network: a VPC with two private subnets in different Availability
# Zones, which is all the Aurora stack needs (the Data API reaches the cluster
# over HTTPS; no inbound database port, no NAT required by default).
#
# Mirrors the VPC the repo's CDK apps expect: meridian-aurora.ts takes vpcId
# and two subnet IDs in distinct zones as context parameters.
# ---------------------------------------------------------------------------

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name_prefix}-meridian"
  }
}

resource "aws_subnet" "private" {
  count = 2

  vpc_id                  = aws_vpc.main.id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)
  availability_zone       = local.azs[count.index]
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name_prefix}-meridian-private-${local.azs[count.index]}"
    Tier = "private"
  }
}

# Optional single-NAT egress for workloads that need it. The Aurora Data API
# path does not require NAT, so it is off by default.
resource "aws_internet_gateway" "main" {
  count  = var.enable_nat_gateway ? 1 : 0
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "${var.name_prefix}-meridian"
  }
}

resource "aws_eip" "nat" {
  count  = var.enable_nat_gateway ? 1 : 0
  domain = "vpc"

  tags = {
    Name = "${var.name_prefix}-meridian-nat"
  }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_nat_gateway" "main" {
  count         = var.enable_nat_gateway ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.private[0].id

  tags = {
    Name = "${var.name_prefix}-meridian-nat"
  }

  depends_on = [aws_internet_gateway.main]
}

resource "aws_route_table" "nat" {
  count  = var.enable_nat_gateway ? 1 : 0
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main[0].id
  }

  tags = {
    Name = "${var.name_prefix}-meridian-nat"
  }
}

resource "aws_route_table_association" "nat" {
  count          = var.enable_nat_gateway ? 2 : 0
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.nat[0].id
}