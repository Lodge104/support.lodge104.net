# -----------------------------------------------------------------------------
# ami-rollout (global) – gated blue/green rollout of new osTicket AMIs:
#
#   Image Builder AVAILABLE ──► dev + test instance refresh
#   test refresh Succeeded (after bake, alarms OK) ──► prod instance refresh
#
# Each refresh launches new instances before terminating old ones
# (min 100 % / max 200 % healthy), waits a bake time and rolls back
# automatically when a gate alarm (_common/monitoring.hcl) fires.
#
# Image Builder distribution can update launch templates itself, but only
# all at once and without an ordering gate; a refresh with auto-rollback
# also needs an explicit ImageId in a launch template version. Hence a small
# Lambda instead of distribution launchTemplateConfigurations.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/ami-rollout"
}

inputs = {
  name           = local.ctx.name
  project        = local.ctx.project
  pipeline_name  = local.ctx.project
  initial_stages = ["dev", "test"]
  promotions     = { test = "prod" }

  # Test must stay healthy this long after its refresh before prod starts.
  bake_time_seconds = 3600
}
