# -----------------------------------------------------------------------------
# acm – one us-east-1 certificate per env, used by both CloudFront and the ALB:
#   <env>.support.lodge104.net + *.<env>.support.lodge104.net (origin.)
#   prod also: support.lodge104.net + www.support.lodge104.net
#   (app_domain_certificate in prod/env.hcl)
#
# Env names validate in the env zone; the production hostnames validate in
# the lodge104.net parent zone (the `zones` map), which already holds ACM
# CNAMEs for the Lightsail-era certificate. Validation record names are
# unique per name+account, so a clash means the same record and
# validation_allow_overwrite_records just adopts it. The certificate does
# not depend on the cutover (prod sets app_domain_certificate early).
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals

  mock_zone_ids = { dev = "Z1111111111111", test = "Z2222222222222", prod = "Z3333333333333" }

  app_domain_sans = local.ctx.app_domain_certificate ? [local.ctx.app_domain, "www.${local.ctx.app_domain}"] : []
}

terraform {
  source = "tfr:///terraform-aws-modules/acm/aws?version=6.3.1"
}

dependency "zone" {
  config_path = "${get_repo_root()}/global/route53-${local.ctx.env}"
  mock_outputs = {
    id = lookup(local.mock_zone_ids, local.ctx.env, "Z0000000000000")
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  domain_name = local.ctx.env_domain
  subject_alternative_names = concat(
    ["*.${local.ctx.env_domain}"],
    local.app_domain_sans,
  )

  validation_method                  = "DNS"
  wait_for_validation                = true
  validation_allow_overwrite_records = true

  zone_id = dependency.zone.outputs.id
  zones   = { for d in local.app_domain_sans : d => local.ctx.parent_zone_id }
}
