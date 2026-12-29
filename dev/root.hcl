# -----------------------------------------------------------------------------
# Root configuration for dev ONLY. The dev shims' find_in_parent_folders
# ("root.hcl") finds this file before the repository's root.hcl, so dev runs
# on Floci (local AWS emulator, dev/floci/README.md): state, provider and
# credentials all point at it. test, prod and global are not affected.
# -----------------------------------------------------------------------------

locals {
  project_name = read_terragrunt_config("${get_repo_root()}/project.hcl").locals.project_name
  endpoint     = "http://localhost:4566"

  services = [
    "acm", "autoscaling", "cloudfront", "cloudwatch", "ec2", "efs", "elbv2",
    "iam", "kms", "logs", "rds", "route53", "s3", "secretsmanager", "ses",
    "sesv2", "sns", "ssm", "sts", "wafv2",
  ]
}

remote_state {
  backend = "s3"
  config = {
    bucket       = "${local.project_name}-terraform-state"
    key          = "dev/${path_relative_to_include()}/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true

    endpoints                   = { s3 = local.endpoint, sts = local.endpoint }
    access_key                  = "test"
    secret_key                  = "test"
    use_path_style              = true
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_requesting_account_id  = true
  }
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    terraform {
      required_version = ">= 1.9.0"
    }

    provider "aws" {
      region                      = "us-east-1"
      access_key                  = "test"
      secret_key                  = "test"
      skip_credentials_validation = true
      skip_metadata_api_check     = true
      s3_use_path_style           = true

      endpoints {
    %{for s in local.services~}
        ${s} = "${local.endpoint}"
    %{endfor~}
      }

      default_tags {
        tags = {
          Project   = "${local.project_name}"
          ManagedBy = "terragrunt"
          Repo      = "Lodge104/support.lodge104.net"
        }
      }
    }
  EOF
}
