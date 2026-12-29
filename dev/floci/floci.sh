#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Runs the dev environment on Floci (local AWS emulator). No AWS account or
# credentials are used. See README.md next to this file.
#
# Usage: dev/floci/floci.sh <command>
#   up       start Floci, build the dev image if missing, apply every dev stack
#   image    rebuild the dev "AMI" (then: replace)
#   apply    terragrunt run --all apply in dev/
#   replace  terminate the dev instance; the ASG launches a fresh one
#   logs     boot log of the dev instance
#   down     remove Floci and everything it created (all dev data is lost)
# -----------------------------------------------------------------------------
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"
compose=(docker compose -f dev/floci/compose.yaml)

# Whatever the shell has configured, nothing here may reach real AWS.
unset AWS_PROFILE AWS_SESSION_TOKEN AWS_SECURITY_TOKEN
export AWS_ENDPOINT_URL=http://localhost:4566
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1 AWS_REGION=us-east-1
export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null

# Floci runs the "AMI" as a container of the host's architecture, so the AMI's
# declared architecture and the instance type have to match it.
case "$(docker version --format '{{.Server.Arch}}')" in
  arm64) ami_arch=arm64 FLOCI_INSTANCE_TYPE=t4g.small ;;
  *) ami_arch=x86_64 FLOCI_INSTANCE_TYPE=t3.small ;;
esac
export FLOCI_INSTANCE_TYPE

# The locally built image, added to Floci's EC2 image catalog.
write_catalog() {
  printf '%s\n' \
    'images:' \
    '  - imageId: ami-osticket-dev' \
    '    dockerImage: osticket-dev:latest' \
    '    name: osticket-dev' \
    '    description: Local stand-in for the osTicket AMI' \
    "    architecture: ${ami_arch}" \
    "    creationDate: '2026-01-01T00:00:00.000Z'" \
    >dev/floci/.image-catalog.yaml
}

setting() { sed -nE "s/^ *$1 *= *\"([^\"]*)\".*/\1/p" _common/shared/osticket.hcl; }
list() { sed -nE "s/^ *$1 *= *\[(.*)\].*/\1/p" _common/shared/osticket.hcl | tr -d '",'; }

build_image() {
  docker build -f dev/floci/Dockerfile -t osticket-dev:latest \
    --build-arg PHP_STREAM="$(setting php_stream)" \
    --build-arg OSTICKET_MINOR="$(setting osticket_minor)" \
    --build-arg PLUGINS_REF="$(setting osticket_plugins_ref)" \
    --build-arg PLUGIN_DIRS="$(list plugin_dirs)" \
    --build-arg PLUGIN_PHARS="$(list plugin_phars)" \
    --build-arg WEB_ROOT="$(setting web_root)" \
    .
}

start() {
  write_catalog
  "${compose[@]}" up -d
  for _ in $(seq 1 60); do
    curl -fs "$AWS_ENDPOINT_URL/_floci/health" >/dev/null && break
    sleep 2
  done
  # What the pipeline would publish; the app stack reads it.
  aws ssm put-parameter --name "$(setting ami_ssm_parameter)" --type String \
    --value ami-osticket-dev --overwrite >/dev/null
}

apply() {
  (cd dev && terragrunt run --all --non-interactive --backend-bootstrap -- apply)
}

instance() {
  aws autoscaling describe-auto-scaling-groups \
    --auto-scaling-group-names net-lodge104-support-dev-osticket \
    --query 'AutoScalingGroups[0].Instances[0].InstanceId' --output text
}

case "${1:-}" in
  up)
    docker image inspect osticket-dev:latest >/dev/null 2>&1 || build_image
    start
    apply
    ;;
  image) build_image ;;
  apply) apply ;;
  replace) aws ec2 terminate-instances --instance-ids "$(instance)" >/dev/null ;;
  logs) docker exec "floci-aws-ec2-$(instance)" cat /var/log/osticket-bootstrap.log ;;
  down)
    write_catalog # compose needs the mounted file to exist
    # Floci's sibling containers and volumes carry the label floci=true.
    mapfile -t ids < <(docker ps -aq --filter label=floci=true)
    ((${#ids[@]})) && docker rm -f "${ids[@]}" >/dev/null
    "${compose[@]}" down
    mapfile -t vols < <(docker volume ls -q --filter label=floci=true)
    ((${#vols[@]})) && docker volume rm "${vols[@]}" >/dev/null
    find dev -type d -name .terragrunt-cache -prune -exec rm -rf {} +
    ;;
  *)
    sed -n '3,14p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
