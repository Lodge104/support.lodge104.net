# -----------------------------------------------------------------------------
# route53-env-delegation – NS + DS records in the lodge104.net parent zone that
# delegate <env>.support.lodge104.net to the per-env zones.
#
# There is no intermediate support.lodge104.net zone: the production
# hostnames (support. / www.support.) are records in the parent zone itself
# (global/route53-prod-cutover), so delegating "support" would break them.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals

  envs = ["dev", "test", "prod"]

  # apply is allowed too: the mocks only matter before the zones exist.
  mock_cmds = ["init", "validate", "plan", "apply", "destroy"]
}

terraform {
  source = "tfr:///terraform-aws-modules/route53/aws?version=6.5.1"
}

dependency "dev_zone" {
  config_path = "${get_repo_root()}/global/route53-dev"
  mock_outputs = {
    name_servers                 = ["ns-1.awsdns-01.net", "ns-2.awsdns-02.org", "ns-3.awsdns-03.co.uk", "ns-4.awsdns-04.com"]
    dnssec_signing_key_ds_record = "12345 13 2 AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
  }
  mock_outputs_allowed_terraform_commands = local.mock_cmds
}

dependency "test_zone" {
  config_path = "${get_repo_root()}/global/route53-test"
  mock_outputs = {
    name_servers                 = ["ns-5.awsdns-05.net", "ns-6.awsdns-06.org", "ns-7.awsdns-07.co.uk", "ns-8.awsdns-08.com"]
    dnssec_signing_key_ds_record = "12345 13 2 BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"
  }
  mock_outputs_allowed_terraform_commands = local.mock_cmds
}

dependency "prod_zone" {
  config_path = "${get_repo_root()}/global/route53-prod"
  mock_outputs = {
    name_servers                 = ["ns-9.awsdns-09.net", "ns-10.awsdns-10.org", "ns-11.awsdns-11.co.uk", "ns-12.awsdns-12.com"]
    dnssec_signing_key_ds_record = "12345 13 2 CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC"
  }
  mock_outputs_allowed_terraform_commands = local.mock_cmds
}

inputs = {
  create_zone = false
  name        = local.ctx.domain # parent zone, looked up by name

  records = merge([
    for env, zone in {
      dev  = dependency.dev_zone.outputs
      test = dependency.test_zone.outputs
      prod = dependency.prod_zone.outputs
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
