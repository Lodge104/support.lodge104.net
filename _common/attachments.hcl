# -----------------------------------------------------------------------------
# attachments – S3 bucket + scoped IAM user for osTicket's storage-s3 plugin.
#
# Env-level knob: `attachments_bucket` in <env>/env.hcl (default
# <project>-<env>-att; osTicket's bucket field takes at most 30 characters). The Lightsail-era files are copied into the
# prod bucket later (docs/migration-lightsail.md). `attachments_replica_region`
# (prod) adds an auto-replicated Glacier Deep Archive copy in that Region.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/osticket-attachments"
}

inputs = {
  bucket_name   = try(local.ctx.env_vars.attachments_bucket, "${local.ctx.name}-att")
  force_destroy = !local.ctx.is_prod

  replica_region = try(local.ctx.env_vars.attachments_replica_region, null)

  iam_user_name                  = "${local.ctx.name}-storage-s3"
  secret_name                    = "${local.ctx.name}-storage-s3"
  secret_recovery_window_in_days = local.ctx.is_prod ? 7 : 0
}
