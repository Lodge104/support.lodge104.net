# -----------------------------------------------------------------------------
# acm – one us-east-1 certificate per env, used by both CloudFront and the ALB:
#   <env_domain> + *.<env_domain> (covers origin. and prod's www.)
# env_domain is support.lodge104.net in prod, <env>.support.lodge104.net
# elsewhere. It validates in the env's own zone, so that zone must be
# delegated first (global/route53-delegation, global/route53-env-delegation).
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals

  mock_zone_ids = { dev = "Z1111111111111", test = "Z2222222222222", prod = "Z3333333333333" }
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
  domain_name               = local.ctx.env_domain
  subject_alternative_names = ["*.${local.ctx.env_domain}"]

  key_algorithm = "EC_secp384r1" # ECDSA P-384

  validation_method                  = "DNS"
  wait_for_validation                = true
  validation_allow_overwrite_records = true

  zone_id = dependency.zone.outputs.id
}
