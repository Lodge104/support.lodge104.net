# -----------------------------------------------------------------------------
# Root Terragrunt configuration (root.hcl)
# Remote state backend and the generated AWS provider for every stack.
#
# Every stack includes it with
#   include "root" { path = find_in_parent_folders("root.hcl") }
# The state key is derived from path_relative_to_include(), i.e. the stack path
# relative to this file. Env/region context is resolved by _common/_env.hcl.
# -----------------------------------------------------------------------------

locals {
  project_vars = read_terragrunt_config(find_in_parent_folders("project.hcl"))
  project_name = local.project_vars.locals.project_name
}

remote_state {
  backend = "s3"
  config = {
    bucket       = "${local.project_name}-terraform-state"
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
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

    # Region comes from AWS_DEFAULT_REGION / the profile; every resource
    # gets the project tags below.
    provider "aws" {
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
