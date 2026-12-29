# Dev-only override of _common/route53.hcl: see acm.hcl.
dependency "zone" {
  config_path  = "../route53-dev"
  skip_outputs = true
}
