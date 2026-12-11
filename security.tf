variable "identity_center_arn" {
  type    = string
  default = null
}

resource "aws_ssoadmin_permission_set" "review" {
  count            = var.identity_center_arn == null ? 0 : 1
  instance_arn     = var.identity_center_arn
  name             = "${var.prefix}-SecurityReview"
  session_duration = "PT1H"
}

resource "aws_ssoadmin_managed_policy_attachment" "review" {
  count              = var.identity_center_arn == null ? 0 : 1
  instance_arn       = var.identity_center_arn
  permission_set_arn = aws_ssoadmin_permission_set.review[0].arn
  managed_policy_arn = "arn:aws:iam::aws:policy/SecurityAudit"
}

variable "enable_member_security" {
  type    = bool
  default = false
  validation {
    condition     = !var.enable_member_security || var.workload_account_id != null
    error_message = "Supply a workload account for security services."
  }
}

variable "config_delivery" {
  type    = object({ bucket = string, role_arn = string })
  default = null
  validation {
    condition = var.config_delivery == null ? true : (
      var.workload_account_id != null &&
      startswith(var.config_delivery.role_arn, "arn:aws:iam::${coalesce(var.workload_account_id, "missing")}:role/") &&
      length(var.config_delivery.bucket) >= 3
    )
    error_message = "Provide a workload recorder role and a prepared delivery bucket."
  }
}

resource "aws_config_configuration_recorder" "member" {
  provider = aws.workload
  count    = var.config_delivery == null ? 0 : 1
  name     = "${var.prefix}-recorder"
  role_arn = var.config_delivery.role_arn
  recording_group {
    all_supported                 = true
    include_global_resource_types = true
  }
}

resource "aws_config_delivery_channel" "member" {
  provider       = aws.workload
  count          = var.config_delivery == null ? 0 : 1
  name           = "${var.prefix}-delivery"
  s3_bucket_name = var.config_delivery.bucket
  depends_on     = [aws_config_configuration_recorder.member]
}

resource "aws_config_configuration_recorder_status" "member" {
  provider   = aws.workload
  count      = var.config_delivery == null ? 0 : 1
  name       = aws_config_configuration_recorder.member[0].name
  is_enabled = true
  depends_on = [aws_config_delivery_channel.member]
}

resource "aws_guardduty_detector" "member" {
  provider = aws.workload
  count    = var.enable_member_security ? 1 : 0
  enable   = true
}

resource "aws_securityhub_account" "member" {
  provider                 = aws.workload
  count                    = var.enable_member_security ? 1 : 0
  enable_default_standards = false
}

resource "aws_securityhub_standards_subscription" "foundational" {
  provider      = aws.workload
  count         = var.enable_member_security ? 1 : 0
  standards_arn = "arn:aws:securityhub:${var.region}::standards/aws-foundational-security-best-practices/v/1.0.0"
  depends_on    = [aws_securityhub_account.member, aws_config_configuration_recorder_status.member]
}
