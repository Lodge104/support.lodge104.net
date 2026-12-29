# -----------------------------------------------------------------------------
# github-oidc (global) – GitHub Actions OIDC provider and the per-environment
# roles the AMI deploy workflow assumes. Apply with administrator credentials;
# the workflow cannot change its own permissions.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  ost = read_terragrunt_config("${get_repo_root()}/_common/shared/osticket.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/github-oidc"
}

inputs = {
  project           = local.ctx.project
  environments      = ["test", "prod"]
  state_bucket      = "${local.ctx.project}-terraform-state"
  ami_ssm_parameter = local.ost.ami_ssm_parameter

  github_owner         = "Lodge104"
  github_owner_id      = "16073094"
  github_repository    = "support.lodge104.net"
  github_repository_id = "1510122104"
}
