#!/usr/bin/env bash
# Deploy an AMI to one environment: pin it, apply the launch template (so
# Terraform state records it), then run a gated instance refresh and wait.
# On failure the pin and launch template go back to the running AMI.
#
#   scripts/ami-deploy.sh <env> <ami-id>
#
# BAKE_TIME_SECONDS   healthy time (alarms OK) before success   (default 0)
# ALLOW_OLDER=true    permit an AMI older than the running one  (rollback)
set -euo pipefail

env=${1:?usage: ami-deploy.sh <env> <ami-id>}
ami=${2:?usage: ami-deploy.sh <env> <ami-id>}
export AWS_REGION=${AWS_REGION:-us-east-1}
export AWS_DEFAULT_REGION=$AWS_REGION

project=net-lodge104-support
asg="$project-$env-osticket"
pin="/$project/$env/ami-id"
stack="$(cd "$(dirname "$0")/.." && pwd)/$env/$AWS_REGION/app"
log=$(mktemp)
restore=""

die() { echo "::error::$*" >&2; exit 1; }

describe_group() {
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$asg" \
    --query 'AutoScalingGroups[0]' --output json
}

latest="\$Latest" # literal EC2 version name

template_version() { # <launch-template-id> <version>
  aws ec2 describe-launch-template-versions --launch-template-id "$1" --versions "$2" \
    --query 'LaunchTemplateVersions[0]' --output json
}

set_pin() {
  aws ssm put-parameter --name "$pin" --type String --value "$1" --overwrite >/dev/null
}

# Output stays out of the public job log except for errors.
apply_template() {
  if ! (cd "$stack" && terragrunt apply -auto-approve -input=false -no-color \
    -target=aws_launch_template.app) >"$log" 2>&1; then
    grep -A8 -E 'Error|ERROR' "$log" | head -60 >&2
    return 1
  fi
}

on_exit() {
  status=$?
  if [[ -n $restore ]]; then
    echo "Restoring $env to $restore"
    set_pin "$restore" && apply_template ||
      echo "::error::Could not restore the pin/launch template to $restore; fix $pin by hand."
  fi
  rm -f "$log"
  exit "$status"
}
trap on_exit EXIT

group=$(describe_group)
[[ $group != null ]] || die "$asg does not exist"
spec=$(jq -c '.MixedInstancesPolicy.LaunchTemplate.LaunchTemplateSpecification' <<<"$group")
lt=$(jq -r '.LaunchTemplateId' <<<"$spec")
running_version=$(jq -r '.Version' <<<"$spec")
running=$(template_version "$lt" "$running_version" | jq -r '.LaunchTemplateData.ImageId')
latest_version=$(template_version "$lt" "$latest" | jq -r '.VersionNumber')

active=$(aws autoscaling describe-instance-refreshes --auto-scaling-group-name "$asg" --max-records 5 |
  jq '[.InstanceRefreshes[] | select(.Status | IN("Pending", "InProgress", "Cancelling", "RollbackInProgress", "Baking"))] | length')
[[ $active == 0 ]] || die "$asg already has an instance refresh in progress"

if [[ $running == "$ami" && $running_version == "$latest_version" ]]; then
  set_pin "$ami"
  echo "$asg already runs $ami"
  exit 0
fi

created() {
  aws ec2 describe-images --image-ids "$1" --query 'Images[0].CreationDate' --output text
}
if [[ $running != "$ami" && ${ALLOW_OLDER:-false} != true ]]; then
  new_date=$(created "$ami")
  old_date=$(created "$running")
  [[ $new_date > $old_date ]] || die "$ami is older than the running $running (stale run?)"
fi

echo "$asg: $running -> $ami"
restore=$running
set_pin "$ami"
apply_template

new=$(template_version "$lt" "$latest")
version=$(jq -r '.VersionNumber' <<<"$new")
[[ $(jq -r '.LaunchTemplateData.ImageId' <<<"$new") == "$ami" ]] ||
  die "launch template version $version does not carry $ami"

desired=$(jq -c --arg v "$version" \
  '{MixedInstancesPolicy: (.MixedInstancesPolicy | .LaunchTemplate.LaunchTemplateSpecification |= {LaunchTemplateId, Version: $v})}' <<<"$group")
preferences=$(jq -c --argjson bake "${BAKE_TIME_SECONDS:-0}" '
  ([.Tags[] | select(.Key == "osticket:rollout-alarms") | .Value | split(",")[] | select(. != "")]) as $alarms
  | {MinHealthyPercentage: 100, MaxHealthyPercentage: 200, InstanceWarmup: 120,
     SkipMatching: true, AutoRollback: true, BakeTime: $bake}
  + (if ($alarms | length) > 0 then {AlarmSpecification: {Alarms: $alarms}} else {} end)' <<<"$group")

refresh=$(aws autoscaling start-instance-refresh --auto-scaling-group-name "$asg" --strategy Rolling \
  --desired-configuration "$desired" --preferences "$preferences" \
  --query InstanceRefreshId --output text)
# From here the refresh decides: restore only if it ends unsuccessfully.
restore=""
echo "instance refresh $refresh started"

while true; do
  state=$(aws autoscaling describe-instance-refreshes --auto-scaling-group-name "$asg" \
    --instance-refresh-ids "$refresh" --query 'InstanceRefreshes[0].Status' --output text)
  echo "$(date -u +%H:%M:%S) $state"
  case $state in
    Successful) exit 0 ;;
    Failed | Cancelled | RollbackSuccessful)
      restore=$running
      die "instance refresh $state"
      ;;
    RollbackFailed) die "instance refresh rollback failed; check $asg now" ;;
  esac
  sleep "${POLL_SECONDS:-30}"
done
