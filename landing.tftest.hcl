mock_provider "aws" {
  mock_data "aws_organizations_organization" {
    defaults = {
      id                = "o-1234567890"
      master_account_id = "111111111111"
      feature_set       = "ALL"
      roots             = [{ id = "r-lab1" }]
      accounts          = [{ id = "111111111111" }, { id = "222222222222" }, { id = "333333333333" }]
    }
  }
}
mock_provider "aws" {
  alias = "network"
}
mock_provider "aws" {
  alias = "workload"
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b"] }
  }
}

variables {
  management_account_id = "111111111111"
}

run "foundation" {
  command = plan
  assert {
    condition = (
      length(aws_organizations_organizational_unit.zone) == 3 &&
      keys(aws_organizations_policy_attachment.baseline) == ["Workloads"] &&
      length(aws_ec2_transit_gateway.hub) == 0 &&
      length(aws_cloudtrail.organization) == 0 &&
      length(aws_vpc.spoke) == 0
    )
    error_message = "Foundation must target only Workloads and skip optional services."
  }
}

run "enterprise" {
  command = plan
  variables {
    profile                = "enterprise"
    network_account_id     = "222222222222"
    workload_account_id    = "333333333333"
    enable_member_security = true
  }
  assert {
    condition = (
      length(aws_ec2_transit_gateway_route_table.segment) == 2 &&
      aws_ec2_transit_gateway.hub[0].default_route_table_propagation == "disable" &&
      length(aws_subnet.private) == 2 &&
      alltrue([for subnet in aws_subnet.private : !subnet.map_public_ip_on_launch]) &&
      aws_guardduty_detector.member[0].enable
    )
    error_message = "Check segmentation, private subnets and detector."
  }
}

run "regulated" {
  command = plan
  variables {
    profile             = "regulated"
    network_account_id  = "222222222222"
    create_trail        = true
    identity_center_arn = "arn:aws:sso:::instance/ssoins-1234567890abcdef"
  }
  assert {
    condition = (
      length(aws_organizations_policy_attachment.recorder) == 1 &&
      length(aws_organizations_policy_attachment.baseline) == 3 &&
      aws_cloudtrail.organization[0].is_organization_trail &&
      aws_cloudtrail.organization[0].enable_log_file_validation &&
      aws_kms_key.audit[0].enable_key_rotation &&
      aws_s3_bucket_public_access_block.archive[0].restrict_public_buckets &&
      aws_ssoadmin_permission_set.review[0].session_duration == "PT1H"
    )
    error_message = "Review restricted controls, audit encryption and access."
  }
}

run "reject_management_as_hub" {
  command = plan
  variables {
    profile            = "enterprise"
    network_account_id = "111111111111"
  }
  expect_failures = [var.network_account_id]
}

run "member_config" {
  command = plan
  variables {
    workload_account_id = "333333333333"
    config_delivery = {
      bucket   = "example-config-delivery"
      role_arn = "arn:aws:iam::333333333333:role/ConfigRecorder"
    }
  }
  assert {
    condition     = aws_config_configuration_recorder_status.member[0].is_enabled
    error_message = "Recorder must start after delivery channel creation."
  }
}
