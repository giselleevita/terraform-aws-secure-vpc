# terraform-aws-secure-vpc

[![CI](https://github.com/giselleevita/terraform-aws-secure-vpc/actions/workflows/terraform-ci.yml/badge.svg)](https://github.com/giselleevita/terraform-aws-secure-vpc/actions/workflows/terraform-ci.yml)
![Terraform](https://img.shields.io/badge/terraform-%3E%3D1.5-purple)
![License](https://img.shields.io/badge/license-MIT-green)

> Terraform module for a two-AZ AWS VPC with public/private subnet tiers, a cost-conscious single NAT gateway, an ALB security group, optional WAF association, and CloudWatch VPC Flow Logs.

For design rationale and limitations, see [docs/CASE_STUDY.md](docs/CASE_STUDY.md).

This repository demonstrates a reviewable VPC baseline, not a complete landing zone. It is intentionally explicit about what is implemented today and what should be added for higher-availability or stricter production environments.

---

## Quick Start

```bash
git clone https://github.com/giselleevita/terraform-aws-secure-vpc.git
cd terraform-aws-secure-vpc/examples/basic
terraform init
terraform plan
```

Reviewing rather than deploying? Inspect `main.tf` (subnets, routing, NAT, ALB,
flow logs) and `variables.tf` (two-AZ input contract), run the CI checks
(`terraform fmt -check`, `validate`, `tflint`, `tfsec`), and read
[SECURITY.md](SECURITY.md) for assumptions and known limitations.

---

## Architecture

```mermaid
flowchart TD
    Internet[Internet] --> IGW[Internet Gateway]
    IGW --> Public[Two public subnets]
    Public --> ALB[Application Load Balancer]
    Public --> NAT[Single NAT gateway]
    NAT --> Private[Two private subnets]
    VPC[VPC Flow Logs] --> CW[CloudWatch Logs]
```

---

## What It Creates

| Area | Implementation |
|---|---|
| Network base | One VPC with DNS support and hostnames enabled |
| Public tier | Two public subnets associated with a public route table and internet gateway |
| Private tier | Two private subnets associated with one private route table |
| Egress | One NAT gateway in the first public subnet for private-subnet outbound internet |
| Edge security | ALB security group allowing 80/443 from `alb_ingress_cidrs` |
| Load balancer | Public Application Load Balancer with optional WAFv2 Web ACL association |
| Visibility | VPC Flow Logs for all traffic to a CloudWatch Logs group using a dedicated rotating customer-managed KMS key |
| Validation | Terraform native policy tests plus fmt/validate, TFLint, and tfsec in CI |

---

## What It Does Not Create

This module does not currently include:

- isolated database subnets
- NAT gateway per AZ
- VPC endpoints for S3, DynamoDB, ECR, SSM, KMS, or CloudWatch Logs
- S3 destination for flow logs
- ALB access logs
- workload security groups beyond the ALB security group
- VPN, Transit Gateway, or VPC peering
- AWS Config rules or GuardDuty

For production environments with strict availability requirements, add NAT per AZ or use private service endpoints to reduce NAT dependency.

---

## Usage

```hcl
module "secure_vpc" {
  source = "git::https://github.com/giselleevita/terraform-aws-secure-vpc.git?ref=v0.1.0"

  name_prefix        = "demo"
  vpc_cidr           = "10.20.0.0/16"
  availability_zones = ["eu-west-1a", "eu-west-1b"]

  public_subnet_cidrs  = ["10.20.1.0/24", "10.20.2.0/24"]
  private_subnet_cidrs = ["10.20.11.0/24", "10.20.12.0/24"]

  alb_ingress_cidrs        = ["203.0.113.0/24"]
  flow_logs_retention_days = 90

  tags = {
    Environment = "dev"
    Owner       = "platform"
  }
}
```

---

## Subnet Tiers

| Tier | Internet Access | Use Case |
|---|---|---|
| Public | Inbound via IGW for ALB/NAT resources | ALB and NAT gateway |
| Private | Outbound through NAT gateway | Application workloads that should not have public IPs |

---

## Security Notes

- The ALB ingress CIDR defaults to `0.0.0.0/0` for internet-facing demos; restrict it for internal or client-specific deployments.
- The ALB security group has outbound `0.0.0.0/0`; workload security groups should be created separately with tighter egress.
- A single NAT gateway is simpler and cheaper, but it is not highly available across AZ failure.
- Flow logs are sent to CloudWatch Logs only. CloudWatch Logs encrypts data by default; this module additionally uses a dedicated customer-managed KMS key with automatic rotation and a key policy restricted to this log group. See [AWS CloudWatch Logs KMS guidance](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/encrypt-log-data-kms.html).
- Upgrading an existing deployment plans a new KMS key and alias and associates the key with the existing log group. This affects newly ingested logs; historical logs keep their prior encryption. Review the plan before applying, including KMS key/API charges and IAM permissions. Do not disable or delete the key while retained logs depend on it. The module schedules key deletion with a 30-day window on destroy.

---

## Requirements

- Terraform >= 1.5
- AWS provider >= 5.0
- IAM permissions for VPC, EC2 networking, Elastic Load Balancing, CloudWatch Logs, IAM role/policy creation for flow logs, customer-managed KMS key/alias management (including `kms:DescribeKey` for association), and optional WAF association

---

## Related

- [terraform-aws-iam-baseline](https://github.com/giselleevita/terraform-aws-iam-baseline) - focused IAM S3 read role module
- [secure-docs-aws](https://github.com/giselleevita/secure-docs-aws) - encrypted document storage pattern with Cognito, Lambda, S3, KMS, and audit logging

---

## Next Improvements

- Add optional isolated subnets.
- Add NAT-per-AZ mode.
- Add VPC endpoints for S3, DynamoDB, ECR, SSM, KMS, and CloudWatch Logs.
- Add ALB access logging.

---

## License

MIT
