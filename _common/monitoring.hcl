# -----------------------------------------------------------------------------
# monitoring – SNS alarm topic and CloudWatch alarms for the osTicket stack.
#
# Two alarms (target 5xx, unhealthy hosts) also gate the AMI deploy: their
# names go to the app stack, which tags the ASG with them, and an instance
# refresh that trips one is failed and rolled back.
#
# Env-level knobs in <env>/env.hcl:
#   alarm_topic_name  existing topic the alarms notify (null = this stack's)
#   alarm_email       subscription to this stack's topic (null = none)
#   schedule          Schedule tag on the alarms (null = always on)
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/monitoring"
}

dependency "alb" {
  config_path = "../alb"
  mock_outputs = {
    arn_suffix    = "app/mock/0000000000000000"
    target_groups = { app = { arn_suffix = "targetgroup/ost-mock/0000000000000000" } }
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "rds" {
  config_path = "../rds"
  mock_outputs = {
    cluster_id = "mock-cluster"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "efs" {
  config_path = "../efs"
  mock_outputs = {
    id = "fs-00000000000000000"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  name                    = local.ctx.name
  alb_arn_suffix          = dependency.alb.outputs.arn_suffix
  target_group_arn_suffix = dependency.alb.outputs.target_groups.app.arn_suffix
  db_cluster_id           = dependency.rds.outputs.cluster_id
  efs_id                  = dependency.efs.outputs.id
  alarm_email             = try(local.ctx.env_vars.alarm_email, null)
  alarm_topic_name        = try(local.ctx.env_vars.alarm_topic_name, null)
  schedule                = try(local.ctx.env_vars.schedule, null)
}
