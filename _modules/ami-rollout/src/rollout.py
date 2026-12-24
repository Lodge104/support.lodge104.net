"""Gated AMI rollout for the osTicket ASGs.

Triggers (EventBridge):
  * Image Builder image AVAILABLE (pipeline <name>): roll the new AMI out to
    the ASGs of the INITIAL_STAGES (dev, test).
  * ASG instance refresh SUCCEEDED for a stage in PROMOTIONS (test -> prod):
    roll the image that stage now runs out to the next stage.
  * ASG instance refresh FAILED / CANCELLED / ROLLBACK SUCCEEDED: re-pin the
    newest launch template version to the image the group still runs.

A rollout creates a launch template version with an explicit ImageId (instance
refresh auto-rollback does not support $Latest/$Default or SSM image
references), makes it the default version and starts an instance refresh with
launch-before-terminate, alarm gating, bake time and auto-rollback.

ASGs are found by tags, set by _modules/osticket-asg:
  osticket:project        PROJECT
  osticket:rollout-stage  dev | test | prod
  osticket:rollout-alarms comma-separated alarm names (refresh gate)
"""

import json
import logging
import os

import boto3
from botocore.exceptions import ClientError

log = logging.getLogger()
log.setLevel(logging.INFO)

asg = boto3.client("autoscaling")
ec2 = boto3.client("ec2")
imagebuilder = boto3.client("imagebuilder")
sns = boto3.client("sns")

PROJECT = os.environ["PROJECT"]
INITIAL_STAGES = [s for s in os.environ["INITIAL_STAGES"].split(",") if s]
PROMOTIONS = json.loads(os.environ["PROMOTIONS"])
BAKE_TIME = int(os.environ.get("BAKE_TIME_SECONDS", "900"))
INSTANCE_WARMUP = int(os.environ.get("INSTANCE_WARMUP_SECONDS", "120"))
TOPIC_ARN = os.environ.get("TOPIC_ARN", "")
REVERTED = {
    "EC2 Auto Scaling Instance Refresh Failed",
    "EC2 Auto Scaling Instance Refresh Cancelled",
    "EC2 Auto Scaling Instance Refresh Rollback Succeeded",
}


def notify(subject, message):
    log.info("%s: %s", subject, message)
    if TOPIC_ARN:
        sns.publish(TopicArn=TOPIC_ARN, Subject=subject[:100], Message=message)


def tags_of(group):
    return {t["Key"]: t["Value"] for t in group.get("Tags", [])}


def find_group(stage):
    pages = asg.get_paginator("describe_auto_scaling_groups").paginate(
        Filters=[
            {"Name": "tag:osticket:project", "Values": [PROJECT]},
            {"Name": "tag:osticket:rollout-stage", "Values": [stage]},
        ]
    )
    groups = [g for p in pages for g in p["AutoScalingGroups"]]
    if len(groups) != 1:
        log.warning("stage %s: expected 1 ASG, found %d", stage, len(groups))
        return None
    return groups[0]


def lt_spec(group):
    mip = group.get("MixedInstancesPolicy")
    if mip:
        return mip["LaunchTemplate"]["LaunchTemplateSpecification"]
    return group["LaunchTemplate"]


def current_image(group):
    spec = lt_spec(group)
    v = ec2.describe_launch_template_versions(
        LaunchTemplateId=spec["LaunchTemplateId"], Versions=[spec["Version"]]
    )["LaunchTemplateVersions"][0]
    return v["VersionNumber"], v["LaunchTemplateData"].get("ImageId")


def refresh_in_progress(name):
    active = {"Pending", "InProgress", "Cancelling", "RollbackInProgress", "Baking"}
    refreshes = asg.describe_instance_refreshes(AutoScalingGroupName=name, MaxRecords=5)
    return any(r["Status"] in active for r in refreshes["InstanceRefreshes"])


def desired_configuration(group, version):
    mip = group.get("MixedInstancesPolicy")
    if mip:
        mip = json.loads(json.dumps(mip))
        mip["LaunchTemplate"]["LaunchTemplateSpecification"] = {
            "LaunchTemplateId": mip["LaunchTemplate"]["LaunchTemplateSpecification"]["LaunchTemplateId"],
            "Version": str(version),
        }
        return {"MixedInstancesPolicy": mip}
    return {
        "LaunchTemplate": {
            "LaunchTemplateId": group["LaunchTemplate"]["LaunchTemplateId"],
            "Version": str(version),
        }
    }


def rollout(stage, image_id, source, force=False):
    group = find_group(stage)
    if group is None:
        return
    name = group["AutoScalingGroupName"]

    _, running = current_image(group)
    if running == image_id and not force:
        log.info("%s already runs %s", name, image_id)
        return
    if refresh_in_progress(name):
        notify(
            f"{PROJECT} {stage}: AMI rollout skipped",
            f"{name} has an instance refresh in progress; {image_id} was not rolled out. "
            "Start it again once the current refresh finishes (see the README).",
        )
        return

    # Build on $Latest, not the running version: it carries template changes
    # Terraform made since the last rollout (failed rollouts are re-pinned, so
    # $Latest never holds a rejected image).
    lt_id = lt_spec(group)["LaunchTemplateId"]
    version = ec2.create_launch_template_version(
        LaunchTemplateId=lt_id,
        SourceVersion="$Latest",
        VersionDescription=f"AMI rollout {image_id} ({source})"[:255],
        LaunchTemplateData={"ImageId": image_id},
    )["LaunchTemplateVersion"]["VersionNumber"]
    ec2.modify_launch_template(LaunchTemplateId=lt_id, DefaultVersion=str(version))

    alarms = [a for a in tags_of(group).get("osticket:rollout-alarms", "").split(",") if a]
    prefs = {
        "MinHealthyPercentage": 100,
        "MaxHealthyPercentage": 200,
        "InstanceWarmup": INSTANCE_WARMUP,
        "SkipMatching": True,
        "AutoRollback": True,
        "BakeTime": BAKE_TIME,
    }
    if alarms:
        prefs["AlarmSpecification"] = {"Alarms": alarms}

    try:
        refresh_id = asg.start_instance_refresh(
            AutoScalingGroupName=name,
            Strategy="Rolling",
            DesiredConfiguration=desired_configuration(group, version),
            Preferences=prefs,
        )["InstanceRefreshId"]
    except ClientError as e:
        notify(f"{PROJECT} {stage}: AMI rollout failed to start", f"{name}: {e}")
        raise

    notify(
        f"{PROJECT} {stage}: AMI rollout started",
        f"{name}: {running} -> {image_id} (launch template {lt_id} v{version}, "
        f"refresh {refresh_id}, source: {source})",
    )


def on_image_available(event):
    arn = event["resources"][0]
    image = imagebuilder.get_image(imageBuildVersionArn=arn)["image"]
    region = event["region"]
    amis = [a["image"] for a in image["outputResources"]["amis"] if a["region"] == region]
    if not amis:
        raise RuntimeError(f"{arn}: no AMI in {region}")
    # One failing stage (e.g. a dev alarm in ALARM rejects the refresh) must
    # not keep the others from getting the image.
    failed = []
    for stage in INITIAL_STAGES:
        try:
            rollout(stage, amis[0], f"Image Builder {image['version']}")
        except Exception:
            log.exception("stage %s failed", stage)
            failed.append(stage)
    if failed:
        raise RuntimeError(f"rollout failed for {failed}")


def on_refresh_succeeded(event):
    name = event["detail"]["AutoScalingGroupName"]
    group = asg.describe_auto_scaling_groups(AutoScalingGroupNames=[name])["AutoScalingGroups"][0]
    tags = tags_of(group)
    if tags.get("osticket:project") != PROJECT:
        return
    stage = tags.get("osticket:rollout-stage")
    target = PROMOTIONS.get(stage)
    if not target:
        return
    _, image_id = current_image(group)
    rollout(target, image_id, f"promoted after {stage} refresh {event['detail']['InstanceRefreshId']}")


def on_refresh_reverted(event):
    """After a failed or rolled-back refresh, make the newest launch template
    version match what the group runs again. Otherwise the next Terraform
    apply (ASG version = latest) would redeploy the rejected AMI."""
    name = event["detail"]["AutoScalingGroupName"]
    group = asg.describe_auto_scaling_groups(AutoScalingGroupNames=[name])["AutoScalingGroups"][0]
    if tags_of(group).get("osticket:project") != PROJECT:
        return
    version, image_id = current_image(group)
    lt_id = lt_spec(group)["LaunchTemplateId"]
    latest = ec2.describe_launch_template_versions(LaunchTemplateId=lt_id, Versions=["$Latest"])[
        "LaunchTemplateVersions"
    ][0]
    if latest["LaunchTemplateData"].get("ImageId") == image_id:
        return
    new = ec2.create_launch_template_version(
        LaunchTemplateId=lt_id,
        SourceVersion=str(version),
        VersionDescription=f"re-pin {image_id} after {event['detail-type']}"[:255],
        LaunchTemplateData={"ImageId": image_id},
    )["LaunchTemplateVersion"]["VersionNumber"]
    ec2.modify_launch_template(LaunchTemplateId=lt_id, DefaultVersion=str(new))
    notify(
        f"{PROJECT}: {name} kept {image_id}",
        f"{event['detail-type']}: rejected {latest['LaunchTemplateData'].get('ImageId')}; "
        f"launch template {lt_id} v{new} re-pins {image_id}.",
    )


def on_manual(event):
    """{"rollout": "<stage>"[, "image_id": "ami-..."]}: refresh a stage with
    the given image (default: the image $Latest carries), e.g. to roll out a
    Terraform launch template change or to roll back."""
    stage = event["rollout"]
    group = find_group(stage)
    if group is None:
        raise RuntimeError(f"no ASG for stage {stage}")
    lt_id = lt_spec(group)["LaunchTemplateId"]
    latest = ec2.describe_launch_template_versions(LaunchTemplateId=lt_id, Versions=["$Latest"])[
        "LaunchTemplateVersions"
    ][0]
    image_id = event.get("image_id") or latest["LaunchTemplateData"]["ImageId"]
    rollout(stage, image_id, "manual", force=True)


def handler(event, _context):
    log.info("event: %s", json.dumps(event))
    if "rollout" in event:
        on_manual(event)
        return
    detail_type = event.get("detail-type")
    if detail_type == "EC2 Image Builder Image State Change":
        if event["detail"]["state"]["status"] == "AVAILABLE":
            on_image_available(event)
    elif detail_type == "EC2 Auto Scaling Instance Refresh Succeeded":
        on_refresh_succeeded(event)
    elif detail_type in REVERTED:
        on_refresh_reverted(event)
    else:
        log.info("ignored: %s", detail_type)
