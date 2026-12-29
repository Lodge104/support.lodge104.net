# -----------------------------------------------------------------------------
# route53 – records in the env zone (<env_domain>: support.lodge104.net in
# prod, <env>.support.lodge104.net elsewhere):
#   <env_domain>         A/AAAA -> CloudFront
#   www.<env_domain>     A/AAAA -> CloudFront (prod only)
#   origin.<env_domain>  A      -> ALB (CloudFront's origin)
# -----------------------------------------------------------------------------

locals {
  ctx    = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  shared = read_terragrunt_config("${get_repo_root()}/_common/shared/route53.hcl").locals

  cloudfront_hosts = merge(
    { cloudfront = local.ctx.env_domain },
    local.ctx.env == "prod" ? { www = "www.${local.ctx.env_domain}" } : {},
  )
  record_types = { ipv4 = "A", ipv6 = "AAAA" }
}

terraform {
  source = "tfr:///terraform-aws-modules/route53/aws?version=6.5.1"
}

dependency "cloudfront" {
  config_path = "../cloudfront"
  mock_outputs = {
    cloudfront_distribution_domain_name    = "d111111abcdef8.cloudfront.net"
    cloudfront_distribution_hosted_zone_id = "Z2FDTNDATAQYW2"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

dependency "alb" {
  config_path = "../alb"
  mock_outputs = {
    dns_name = "mock-alb-123456789.${local.ctx.region}.elb.amazonaws.com"
    zone_id  = "Z35SXDOTRQ7X7K"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

# Ordering only: the zone must exist before records are written into it.
dependency "zone" {
  config_path  = "${get_repo_root()}/global/route53-${local.ctx.env}"
  skip_outputs = true
}

inputs = merge(
  local.shared,
  {
    name = local.ctx.env_domain
    records = merge(concat([
      for key, host in local.cloudfront_hosts : {
        for suffix, type in local.record_types : "${key}_${suffix}" => {
          full_name = host
          type      = type
          alias = {
            name    = dependency.cloudfront.outputs.cloudfront_distribution_domain_name
            zone_id = dependency.cloudfront.outputs.cloudfront_distribution_hosted_zone_id
          }
        }
      }
      ], [{
        origin_alb = {
          name = "origin"
          type = "A"
          alias = {
            name                   = dependency.alb.outputs.dns_name
            zone_id                = dependency.alb.outputs.zone_id
            evaluate_target_health = true
          }
        }
    }])...)
  }
)
