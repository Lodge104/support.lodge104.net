# Dev-only override of _common/acm.hcl: the env zone is a dev stack on Floci,
# not global/route53-dev (which targets real AWS).
dependency "zone" {
  config_path = "../route53-dev"
  mock_outputs = {
    id = "Z1111111111111"
  }
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan", "destroy"]
}
