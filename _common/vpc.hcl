# -----------------------------------------------------------------------------
# vpc – env VPC (public / private subnets across 3 AZs, flow logs).
#
# Env-level knob: `vpc_cidr` in <env>/env.hcl. All subnets are carved out of it
# with cidrsubnet(), so tuning the network = edit that env's env.hcl.
#
# No NAT Gateway (same cost decision as wp.lodge104.net): the osTicket ASG
# runs in the public subnets with SG-scoped inbound access (ALB only) and a
# public IP for egress (dnf, GitHub, SES, IMAP). Aurora and EFS live in the
# private subnets, which have no route to the internet.
# -----------------------------------------------------------------------------

locals {
  ctx  = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  cidr = local.ctx.env_vars.vpc_cidr
}

terraform {
  source = "tfr:///terraform-aws-modules/vpc/aws?version=6.9.0"
}

inputs = {
  name = local.ctx.name
  cidr = local.cidr

  azs             = ["${local.ctx.region}a", "${local.ctx.region}b", "${local.ctx.region}c"]
  private_subnets = [for n in [1, 2, 3] : cidrsubnet(local.cidr, 8, n)]
  public_subnets  = [for n in [101, 102, 103] : cidrsubnet(local.cidr, 8, n)]

  enable_nat_gateway = false
  single_nat_gateway = false

  # Instances in the public subnets need a public IP for egress without NAT.
  map_public_ip_on_launch = true

  enable_dns_hostnames = true
  enable_dns_support   = true

  enable_flow_log                                 = true
  create_flow_log_cloudwatch_log_group            = true
  create_flow_log_cloudwatch_iam_role             = true
  flow_log_cloudwatch_log_group_retention_in_days = 14
}
