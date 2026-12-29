# -----------------------------------------------------------------------------
# route53-delegation – NS + DS records in the lodge104.net parent zone that
# delegate support.lodge104.net to the prod zone (global/route53-prod).
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "tfr:///terraform-aws-modules/route53/aws?version=6.5.1"
}

# No mocks on apply: they must never reach the production delegation.
dependency "prod_zone" {
  config_path = "${get_repo_root()}/global/route53-prod"
  mock_outputs = {
    name_servers                 = ["ns-9.awsdns-09.net", "ns-10.awsdns-10.org", "ns-11.awsdns-11.co.uk", "ns-12.awsdns-12.com"]
    dnssec_signing_key_ds_record = "12345 13 2 CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
}

inputs = {
  create_zone = false
  name        = local.ctx.domain # parent zone, looked up by name

  records = {
    support_delegation = {
      full_name = local.ctx.app_domain
      type      = "NS"
      ttl       = 300
      records   = dependency.prod_zone.outputs.name_servers
    }
    # compact() drops the DS record while the zone has no KSK yet.
    support_ds = {
      full_name = local.ctx.app_domain
      type      = "DS"
      ttl       = 300
      records   = compact([try(dependency.prod_zone.outputs.dnssec_signing_key_ds_record, null)])
    }
  }
}
