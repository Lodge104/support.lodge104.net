# Dev-only override of _common/app.hcl.

# No Image Builder locally: dev/floci/floci.sh publishes the AMI parameter.
dependency "ami_pipeline" {
  config_path  = "${get_repo_root()}/global/ami-pipeline"
  skip_outputs = true
  enabled      = false
}

# Floci runs user data as a script and has no cloud-init, so replace the
# module's cloud-config with a script that writes the same instance.json and
# boots. A Terraform override file leaves the module itself untouched.
generate "floci_override" {
  path      = "floci_override.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    resource "aws_launch_template" "app" {
      user_data = base64encode(join("\n", [
        "#!/bin/bash",
        "set -e",
        "install -d -m 0755 /etc/osticket",
        "(umask 077 && echo '$${base64encode(jsonencode(local.instance_config))}' | base64 -d >/etc/osticket/instance.json)",
        "exec /usr/local/sbin/osticket-dev-boot",
      ]))
    }
  EOF
}

inputs = {
  helpdesk_url = "http://localhost:8080/"
  # Set by floci.sh to match the Docker host's architecture.
  instance_types = [get_env("FLOCI_INSTANCE_TYPE", "t3.small")]
}
