terraform {
  required_version = ">= 1.9, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "5.100.0"
    }
  }
}

variable "management_account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "Supply the expected management account ID."
  }
}

variable "region" {
  default = "us-east-1"
}

variable "prefix" {
  default = "ei"
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,11}$", var.prefix))
    error_message = "Use 2 to 12 lowercase alphanumeric characters starting with a letter."
  }
}

variable "profile" {
  default = "foundation"
  validation {
    condition     = contains(["foundation", "enterprise", "regulated"], var.profile)
    error_message = "Choose foundation, enterprise or regulated."
  }
}

variable "network_account_id" {
  type    = string
  default = null
  validation {
    condition = var.profile == "foundation" ? var.network_account_id == null : (
      can(regex("^[0-9]{12}$", var.network_account_id)) && var.network_account_id != var.management_account_id
    )
    error_message = "Only enterprise and regulated require a separate network account."
  }
}

variable "workload_account_id" {
  type    = string
  default = null
  validation {
    condition = var.workload_account_id == null || (
      can(regex("^[0-9]{12}$", var.workload_account_id)) &&
      var.workload_account_id != var.management_account_id && var.workload_account_id != var.network_account_id
    )
    error_message = "Supply a distinct workload account ID."
  }
}

variable "member_role_name" {
  default = "LandingZoneDeployment"
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.management_account_id]
}

provider "aws" {
  alias               = "network"
  region              = var.region
  allowed_account_ids = [coalesce(var.network_account_id, var.management_account_id)]
  dynamic "assume_role" {
    for_each = var.network_account_id[*]
    content {
      role_arn = "arn:aws:iam::${assume_role.value}:role/${var.member_role_name}"
    }
  }
}

provider "aws" {
  alias               = "workload"
  region              = var.region
  allowed_account_ids = [coalesce(var.workload_account_id, var.management_account_id)]
  dynamic "assume_role" {
    for_each = var.workload_account_id[*]
    content {
      role_arn = "arn:aws:iam::${assume_role.value}:role/${var.member_role_name}"
    }
  }
}

data "aws_organizations_organization" "current" {
  lifecycle {
    postcondition {
      condition = self.master_account_id == var.management_account_id && self.feature_set == "ALL" && alltrue([
        for id in compact([var.network_account_id, var.workload_account_id]) : contains(self.accounts[*].id, id)
      ])
      error_message = "Check the management ID, organization feature set and account membership."
    }
  }
}

locals {
  advanced  = var.profile != "foundation"
  regulated = var.profile == "regulated"
  targets   = setunion(["Workloads"], local.advanced ? ["Sandbox"] : [], local.regulated ? ["Restricted"] : [])
  policies = merge({
    baseline = ["organizations:LeaveOrganization", "cloudtrail:StopLogging", "cloudtrail:DeleteTrail"]
    }, local.regulated ? {
    recorder = ["config:StopConfigurationRecorder", "config:DeleteConfigurationRecorder", "config:DeleteDeliveryChannel"]
  } : {})
}

resource "aws_organizations_organizational_unit" "zone" {
  for_each  = setunion(["Security", "Infrastructure"], local.targets)
  name      = "${var.prefix}-${each.key}"
  parent_id = data.aws_organizations_organization.current.roots[0].id
}

resource "aws_organizations_policy" "boundary" {
  for_each = local.policies
  name     = "${var.prefix}-${each.key}"
  type     = "SERVICE_CONTROL_POLICY"
  content = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Deny", Action = each.value, Resource = "*" }]
  })
}

resource "aws_organizations_policy_attachment" "baseline" {
  for_each  = local.targets
  policy_id = aws_organizations_policy.boundary["baseline"].id
  target_id = aws_organizations_organizational_unit.zone[each.key].id
}

resource "aws_organizations_policy_attachment" "recorder" {
  count     = local.regulated ? 1 : 0
  policy_id = aws_organizations_policy.boundary["recorder"].id
  target_id = aws_organizations_organizational_unit.zone["Restricted"].id
}

output "ou_ids" {
  value = { for name, ou in aws_organizations_organizational_unit.zone : name => ou.id }
}
