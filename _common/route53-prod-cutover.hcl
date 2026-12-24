# -----------------------------------------------------------------------------
# route53-prod-cutover – the production hostnames in the lodge104.net parent
# zone, pointed at the prod CloudFront distribution:
#   support.lodge104.net, www.support.lodge104.net  (A + AAAA alias)
#
# Applying this stack IS the Lightsail -> AWS cutover. Today those names are
# A-alias records to the Lightsail CDN (d20qjikzgqcdex.cloudfront.net), which
# also holds them as CNAME aliases; release them on the Lightsail
# distribution first. allow_overwrite takes over the existing records in
# place (no NXDOMAIN window). Runbook: docs/migration-lightsail.md.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals

  hosts = {
    root = local.ctx.app_domain
    www  = "www.${local.ctx.app_domain}"
  }
  record_types = { ipv4 = "A", ipv6 = "AAAA" }
}

terraform {
  source = "tfr:///terraform-aws-modules/route53/aws?version=6.5.1"
}

dependency "cloudfront" {
  config_path = "${get_repo_root()}/prod/us-east-1/cloudfront"
  mock_outputs = {
    cloudfront_distribution_domain_name    = "d111111abcdef8.cloudfront.net"
    cloudfront_distribution_hosted_zone_id = "Z2FDTNDATAQYW2"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
}

inputs = {
  create_zone = false
  name        = local.ctx.domain # parent zone, looked up by name

  records = merge([
    for key, host in local.hosts : {
      for suffix, type in local.record_types : "${key}_${suffix}" => {
        full_name       = host
        type            = type
        allow_overwrite = true
        alias = {
          name    = dependency.cloudfront.outputs.cloudfront_distribution_domain_name
          zone_id = dependency.cloudfront.outputs.cloudfront_distribution_hosted_zone_id
        }
      }
    }
  ]...)
}
