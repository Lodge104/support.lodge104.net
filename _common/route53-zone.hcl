# -----------------------------------------------------------------------------
# route53-zone – one public hosted zone per env: support.lodge104.net for prod,
# <env>.support.lodge104.net for the others.
#
# Used by global/route53-{dev,test,prod}. The env comes from the stack folder
# name (route53-<env>), so the shims stay identical. DNSSEC signing is on; the
# DS records are published by global/route53-delegation (prod, in lodge104.net)
# and global/route53-env-delegation (dev/test, in the prod zone).
# -----------------------------------------------------------------------------

locals {
  ctx    = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  shared = read_terragrunt_config("${get_repo_root()}/_common/shared/route53.hcl").locals

  zone_env  = trimprefix(local.ctx.stack_name, "route53-")
  zone_name = local.zone_env == "prod" ? local.ctx.app_domain : "${local.zone_env}.${local.ctx.app_domain}"
}

terraform {
  source = "tfr:///terraform-aws-modules/route53/aws?version=6.5.1"
}

inputs = merge(
  local.shared,
  {
    create_zone   = true
    name          = local.zone_name
    enable_dnssec = true
    records       = {}
  }
)
