# -----------------------------------------------------------------------------
# route53-zone – one public hosted zone per env: <env>.support.lodge104.net.
#
# Used by global/route53-{dev,test,prod}. The env comes from the stack folder
# name (route53-<env>), so the shims stay identical. DNSSEC signing is on; the
# DS record is published in the parent zone by global/route53-env-delegation.
# -----------------------------------------------------------------------------

locals {
  ctx    = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  shared = read_terragrunt_config("${get_repo_root()}/_common/shared/route53.hcl").locals

  zone_env  = trimprefix(local.ctx.stack_name, "route53-")
  zone_name = "${local.zone_env}.${local.ctx.app_domain}"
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
