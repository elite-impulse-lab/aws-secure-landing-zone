resource "aws_ec2_transit_gateway" "hub" {
  provider                        = aws.network
  count                           = local.advanced ? 1 : 0
  auto_accept_shared_attachments  = "disable"
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  tags                            = { Name = "${var.prefix}-hub" }
}

resource "aws_ec2_transit_gateway_route_table" "segment" {
  provider           = aws.network
  for_each           = local.advanced ? local.targets : toset([])
  transit_gateway_id = aws_ec2_transit_gateway.hub[0].id
  tags               = { Name = "${var.prefix}-${each.key}" }
}

locals {
  member = var.workload_account_id == null ? 0 : 1
}

resource "aws_vpc" "spoke" {
  provider             = aws.workload
  count                = local.member
  cidr_block           = "10.48.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "${var.prefix}-spoke" }
}

data "aws_availability_zones" "available" {
  provider = aws.workload
  count    = local.member
  state    = "available"
  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }
}

resource "aws_subnet" "private" {
  provider                = aws.workload
  count                   = local.member * 2
  vpc_id                  = aws_vpc.spoke[0].id
  cidr_block              = cidrsubnet(aws_vpc.spoke[0].cidr_block, 8, count.index)
  availability_zone       = data.aws_availability_zones.available[0].names[count.index]
  map_public_ip_on_launch = false
  tags                    = { Name = "${var.prefix}-private-${count.index}" }
}

output "transit_gateway_id" {
  value = one(aws_ec2_transit_gateway.hub[*].id)
}

output "spoke_id" {
  value = one(aws_vpc.spoke[*].id)
}
