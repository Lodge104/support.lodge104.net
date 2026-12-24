# -----------------------------------------------------------------------------
# ami-pipeline (global) – weekly EC2 Image Builder pipeline for the osTicket
# AMI: newest AL2023 arm64 + dnf --releasever=latest, httpd, PHP and the
# newest osTicket patch release in the pinned minor (_common/shared/
# osticket.hcl). Each AVAILABLE image writes its ID to the SSM parameter and
# starts the gated rollout (global/ami-rollout).
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  ost = read_terragrunt_config("${get_repo_root()}/_common/shared/osticket.hcl").locals
}

terraform {
  source = "${get_repo_root()}//_modules/image-pipeline"
}

inputs = {
  name         = local.ctx.project
  parent_image = "arn:aws:imagebuilder:${local.ctx.region}:aws:image/amazon-linux-2023-arm64/x.x.x"

  php_stream           = local.ost.php_stream
  osticket_minor       = local.ost.osticket_minor
  osticket_plugins_ref = local.ost.osticket_plugins_ref
  plugin_dirs          = local.ost.plugin_dirs
  plugin_phars         = local.ost.plugin_phars
  web_root             = local.ost.web_root
  ssm_parameter_name   = local.ost.ami_ssm_parameter

  # Monday 01:00 US Central; dev/test pick the image up right away, prod
  # after test has baked (global/ami-rollout).
  schedule_expression = "cron(0 1 ? * mon *)"
  schedule_timezone   = "America/Chicago"
  keep_images         = 6
}
