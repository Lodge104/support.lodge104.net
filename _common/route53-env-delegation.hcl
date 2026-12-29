# -----------------------------------------------------------------------------
# route53-env-delegation – NS + DS records in the prod zone support.lodge104.net
# that delegate <env>.support.lodge104.net to the dev and test zones.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals

}

terraform {
  source = "tfr:///terraform-aws-modules/route53/aws?version=6.5.1"
}

# No mocks on apply: they must never reach the production delegations.
dependency "dev_zone" {
  config_path = "${get_repo_root()}/global/route53-dev"
  mock_outputs = {
    name_servers                 = ["ns-1.awsdns-01.net", "ns-2.awsdns-02.org", "ns-3.awsdns-03.co.uk", "ns-4.awsdns-04.com"]
    dnssec_signing_key_ds_record = "12345 13 2 AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
}

dependency "test_zone" {
  config_path = "${get_repo_root()}/global/route53-test"
  mock_outputs = {
    name_servers                 = ["ns-5.awsdns-05.net", "ns-6.awsdns-06.org", "ns-7.awsdns-07.co.uk", "ns-8.awsdns-08.com"]
    dnssec_signing_key_ds_record = "12345 13 2 BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
}

# Ordering only: the records are written into the prod zone.
dependency "prod_zone" {
  config_path  = "${get_repo_root()}/global/route53-prod"
  skip_outputs = true
}

inputs = {
  create_zone = false
  name        = local.ctx.app_domain # prod zone, looked up by name

  records = merge([
    for env, zone in {
      dev  = dependency.dev_zone.outputs
      test = dependency.test_zone.outputs
      } : {
      "${env}_delegation" = {
        full_name = "${env}.${local.ctx.app_domain}"
        type      = "NS"
        ttl       = 300
        records   = zone.name_servers
      }
      # The DS record links the parent's DNSSEC chain of trust to the env
      # zone. compact() drops it while the zone has no KSK yet.
      "${env}_ds" = {
        full_name = "${env}.${local.ctx.app_domain}"
        type      = "DS"
        ttl       = 300
        records   = compact([try(zone.dnssec_signing_key_ds_record, null)])
      }
    }
  ]...)
}
