mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["eu-west-1a", "eu-west-1b", "eu-west-1c"]
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_region" {
    defaults = {
      name = "eu-west-1"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn    = "arn:aws:kms:eu-west-1:123456789012:key/12345678-1234-1234-1234-123456789012"
      key_id = "12345678-1234-1234-1234-123456789012"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{}"
    }
  }
}

variables {
  name_prefix        = "secure-test"
  availability_zones = ["eu-west-1a", "eu-west-1b"]
}

run "secure_network_defaults" {
  command = plan

  assert {
    condition     = length(aws_subnet.public) == 2 && length(aws_subnet.private) == 2
    error_message = "The module must create exactly two public and two private subnets."
  }

  assert {
    condition     = alltrue([for subnet in aws_subnet.private : subnet.map_public_ip_on_launch == false])
    error_message = "Private subnets must never auto-assign public IP addresses."
  }

  assert {
    condition     = aws_flow_log.this.traffic_type == "ALL"
    error_message = "VPC flow logs must capture accepted and rejected traffic."
  }

  assert {
    condition     = aws_lb.this.enable_deletion_protection == true
    error_message = "ALB deletion protection must be enabled by default."
  }

  assert {
    condition     = length(aws_wafv2_web_acl_association.alb) == 0
    error_message = "The default null WAF ARN must produce a valid plan without an association."
  }
}

run "rejects_wrong_subnet_count" {
  command = plan

  variables {
    public_subnet_cidrs = ["10.20.1.0/24"]
  }

  expect_failures = [var.public_subnet_cidrs]
}

# Uses Terraform's mocked AWS provider: no real infrastructure is provisioned.
run "scoped_flow_log_encryption" {
  command = apply

  assert {
    condition     = aws_cloudwatch_log_group.flow_logs.kms_key_id == aws_kms_key.flow_logs.arn && aws_kms_key.flow_logs.enable_key_rotation
    error_message = "Flow logs must use the dedicated customer-managed key with rotation enabled."
  }

  assert {
    condition     = aws_kms_alias.flow_logs.target_key_id == aws_kms_key.flow_logs.key_id
    error_message = "The managed key alias must point to the flow-logs key."
  }

  assert {
    condition     = one([for statement in jsondecode(aws_kms_key.flow_logs.policy).Statement : statement if statement.Sid == "AllowOnlyThisLogGroup"]).Principal.Service == "logs.eu-west-1.amazonaws.com"
    error_message = "Only the correct regional Logs service principal may use this policy grant."
  }

  assert {
    condition     = one([for statement in jsondecode(aws_kms_key.flow_logs.policy).Statement : statement if statement.Sid == "AllowOnlyThisLogGroup"]).Condition.ArnEquals["kms:EncryptionContext:aws:logs:arn"] == "arn:aws:logs:eu-west-1:123456789012:log-group:/aws/vpc/secure-test/flow-logs"
    error_message = "KMS service access must be scoped to the exact log-group ARN, without a wildcard."
  }

  assert {
    condition     = one([for statement in jsondecode(aws_kms_key.flow_logs.policy).Statement : statement if statement.Sid == "EnableAccountIAMPermissions"]).Principal.AWS == "arn:aws:iam::123456789012:root"
    error_message = "Account IAM delegation must be preserved to prevent key-administration lockout."
  }

  assert {
    condition     = toset(one([for statement in data.aws_iam_policy_document.flow_logs_permissions.statement : statement if statement.sid == "AllowFlowLogsKMSViaCloudWatch"]).resources) == toset([aws_kms_key.flow_logs.arn]) && one(one([for statement in data.aws_iam_policy_document.flow_logs_permissions.statement : statement if statement.sid == "AllowFlowLogsKMSViaCloudWatch"]).condition).variable == "kms:ViaService" && toset(one(one([for statement in data.aws_iam_policy_document.flow_logs_permissions.statement : statement if statement.sid == "AllowFlowLogsKMSViaCloudWatch"]).condition).values) == toset(["logs.eu-west-1.amazonaws.com"])
    error_message = "The flow-log role must only use the dedicated KMS key through regional CloudWatch Logs."
  }
}
