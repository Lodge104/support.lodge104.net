# -----------------------------------------------------------------------------
# efs – shared, persistent file system for the osTicket web tier, mounted at
# /mnt/efs on every instance (TLS, IAM auth). Holds what must survive an
# instance replacement and be identical on every instance:
#   - attachments stored by the storage-fs plugin (if used instead of S3)
#   - the cron lock file (only one instance runs api/cron.php at a time)
#   - shared, rotated Apache/osTicket logs are NOT kept here (CloudWatch).
# Code is baked into the AMI, so EFS never holds PHP.
#
# Mount targets live in the private subnets; NFS is allowed from the app
# security group only (_modules/osticket-asg). Prod enables AWS Backup.
# -----------------------------------------------------------------------------

locals {
  ctx = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
}

terraform {
  source = "tfr:///terraform-aws-modules/efs/aws?version=2.2.1"
}

dependency "vpc" {
  config_path = "../vpc"
  mock_outputs = {
    vpc_id          = "vpc-00000000000000000"
    private_subnets = ["subnet-00000000000000001", "subnet-00000000000000002", "subnet-00000000000000003"]
  }
  mock_outputs_allowed_terraform_commands = local.ctx.mock_outputs_allowed_terraform_commands
  mock_outputs_merge_strategy_with_state  = "shallow"
}

inputs = {
  name           = local.ctx.name
  creation_token = local.ctx.name
  encrypted      = true

  throughput_mode  = "elastic"
  performance_mode = "generalPurpose"

  lifecycle_policy = {
    transition_to_ia                    = "AFTER_30_DAYS"
    transition_to_primary_storage_class = "AFTER_1_ACCESS"
  }

  mount_targets = {
    for i, subnet in dependency.vpc.outputs.private_subnets : "az${i}" => { subnet_id = subnet }
  }

  # NFS ingress is added by the app stack (rule referencing the app SG), so
  # the EFS SG has no dependency on the app.
  security_group_name        = "${local.ctx.name}-efs"
  security_group_description = "osTicket EFS mount targets (NFS from the app SG)"
  security_group_vpc_id      = dependency.vpc.outputs.vpc_id

  # Require TLS and IAM for every mount: instances mount with -o tls,iam and
  # their role grants ClientMount/ClientWrite (_modules/osticket-asg). The
  # module's "allow anyone via a mount target" statement is turned off so
  # network access alone is not enough.
  deny_nonsecure_transport                  = true
  deny_nonsecure_transport_via_mount_target = false

  create_backup_policy = true
  enable_backup_policy = local.ctx.is_prod
}
