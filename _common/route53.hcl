# -----------------------------------------------------------------------------
# route53 – records in the env zone <env>.support.lodge104.net:
#   <env>.support.lodge104.net         A/AAAA -> CloudFront
#   origin.<env>.support.lodge104.net  A      -> ALB (CloudFront's origin)
# -----------------------------------------------------------------------------

locals {
  ctx    = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  shared = read_terragrunt_config("${get_repo_root()}/_common/shared/route53.hcl").locals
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
    records = {
      cloudfront_ipv4 = {
        full_name = local.ctx.env_domain
        type      = "A"
        alias = {
          name    = dependency.cloudfront.outputs.cloudfront_distribution_domain_name
          zone_id = dependency.cloudfront.outputs.cloudfront_distribution_hosted_zone_id
        }
      }
      cloudfront_ipv6 = {
        full_name = local.ctx.env_domain
        type      = "AAAA"
        alias = {
          name    = dependency.cloudfront.outputs.cloudfront_distribution_domain_name
          zone_id = dependency.cloudfront.outputs.cloudfront_distribution_hosted_zone_id
        }
      }
      origin_alb = {
        name = "origin"
        type = "A"
        alias = {
          name                   = dependency.alb.outputs.dns_name
          zone_id                = dependency.alb.outputs.zone_id
          evaluate_target_health = true
        }
      }
    }
  }
)
