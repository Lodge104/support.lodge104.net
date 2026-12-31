# -----------------------------------------------------------------------------
# app – osTicket web tier: launch template + ASG (LAMP on AL2023 arm64,
# AMI from global/ami-pipeline), instance role, app secret, log groups and
# the SG rules that open EFS (NFS) and Aurora (MySQL) to the instances.
#
# Env-level knobs: `app` in <env>/env.hcl (instance_types, min/max/desired) and
# `schedule` (Schedule tag on the ASG; null = always running).
#
# allow_install: dev/test run the osTicket installer on an empty database.
# Prod never does -- its database is imported from Lightsail and the prod
# secret's secret_salt is set to the Lightsail SECRET_SALT before the first
# instance boots (docs/migration-lightsail.md).
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  ost = read_terragrunt_config("${get_repo_root()}/_common/shared/osticket.hcl").locals
  rds = read_terragrunt_config("${get_repo_root()}/_common/shared/rds.hcl").locals
  app = local.ctx.env_vars.app
}

terraform {
  source = "${get_repo_root()}//_modules/osticket-asg"
}

dependency "vpc" {
  config_path = "../vpc"
  mock_outputs = {
    vpc_id         = "vpc-00000000000000000"
    public_subnets = ["subnet-00000000000000101", "subnet-00000000000000102", "subnet-00000000000000103"]
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "alb" {
  config_path = "../alb"
  mock_outputs = {
    security_group_id = "sg-00000000000000001"
    target_groups     = { app = { arn = "arn:aws:elasticloadbalancing:${local.ctx.region}:123456789012:targetgroup/ost-mock/0000000000000000" } }
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "efs" {
  config_path = "../efs"
  mock_outputs = {
    id                = "fs-00000000000000000"
    arn               = "arn:aws:elasticfilesystem:${local.ctx.region}:123456789012:file-system/fs-00000000000000000"
    security_group_id = "sg-00000000000000002"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "rds" {
  config_path = "../rds"
  mock_outputs = {
    cluster_endpoint           = "mock.cluster-000000000000.${local.ctx.region}.rds.amazonaws.com"
    security_group_id          = "sg-00000000000000003"
    cluster_master_user_secret = [{ secret_arn = "arn:aws:secretsmanager:${local.ctx.region}:123456789012:secret:rds!cluster-mock-000000" }]
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "monitoring" {
  config_path = "../monitoring"
  mock_outputs = {
    rollout_alarm_names = ["mock-target-5xx", "mock-unhealthy-hosts"]
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

# Ordering only: the AMI SSM parameter exists once the first image is built.
dependency "ami_pipeline" {
  config_path  = "${get_repo_root()}/global/ami-pipeline"
  skip_outputs = true
}

inputs = {
  name    = local.ctx.name
  project = local.ctx.project
  env     = local.ctx.env

  schedule = try(local.ctx.env_vars.schedule, null)

  vpc_id                = dependency.vpc.outputs.vpc_id
  subnet_ids            = dependency.vpc.outputs.public_subnets
  alb_security_group_id = dependency.alb.outputs.security_group_id
  target_group_arn      = dependency.alb.outputs.target_groups.app.arn
  efs_id                = dependency.efs.outputs.id
  efs_arn               = dependency.efs.outputs.arn
  efs_security_group_id = dependency.efs.outputs.security_group_id
  db_security_group_id  = dependency.rds.outputs.security_group_id

  instance_types   = local.app.instance_types
  min_size         = local.app.min_size
  max_size         = local.app.max_size
  desired_capacity = local.app.desired_capacity

  ami_ssm_parameter   = local.ost.ami_ssm_parameter
  rollout_alarm_names = dependency.monitoring.outputs.rollout_alarm_names

  db_host              = dependency.rds.outputs.cluster_endpoint
  db_name              = local.rds.database_name
  db_user              = local.ost.db_user
  db_master_secret_arn = dependency.rds.outputs.cluster_master_user_secret[0].secret_arn
  table_prefix         = local.ost.table_prefix

  allow_install  = !local.ctx.is_prod
  auto_upgrade   = true
  helpdesk_name  = local.ost.helpdesk_name
  helpdesk_url   = "https://${local.ctx.env_domain}/"
  system_email   = local.ctx.is_prod ? "support@${local.ctx.domain}" : "helpdesk@${local.ctx.env_domain}"
  admin_email    = local.ost.admin_email
  admin_username = local.ost.admin_username
  timezone       = local.ost.timezone

  log_retention_in_days          = local.ctx.is_prod ? 90 : 14
  secret_recovery_window_in_days = local.ctx.is_prod ? 7 : 0
}
