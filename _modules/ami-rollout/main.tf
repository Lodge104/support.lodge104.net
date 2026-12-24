terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account = data.aws_caller_identity.current.account_id
  region  = data.aws_region.current.region
  arn     = "arn:${data.aws_partition.current.partition}"
}

data "archive_file" "lambda" {
  type        = "zip"
  source_file = "${path.module}/src/rollout.py"
  output_path = "${path.module}/.build/rollout.zip"
}

# -----------------------------------------------------------------------------
# IAM
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.name}-ami-rollout"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "this" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }

  statement {
    sid       = "Read"
    actions   = ["autoscaling:DescribeAutoScalingGroups", "autoscaling:DescribeInstanceRefreshes", "ec2:DescribeLaunchTemplateVersions", "ec2:DescribeLaunchTemplates"]
    resources = ["*"]
  }

  statement {
    sid       = "ImageBuilder"
    actions   = ["imagebuilder:GetImage"]
    resources = ["${local.arn}:imagebuilder:${local.region}:${local.account}:image/${lower(var.pipeline_name)}/*"]
  }

  # Only ASGs/launch templates tagged for this project.
  statement {
    sid       = "Refresh"
    actions   = ["autoscaling:StartInstanceRefresh"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/osticket:project"
      values   = [var.project]
    }
  }

  statement {
    sid       = "LaunchTemplates"
    actions   = ["ec2:CreateLaunchTemplateVersion", "ec2:ModifyLaunchTemplate"]
    resources = ["${local.arn}:ec2:${local.region}:${local.account}:launch-template/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/osticket:project"
      values   = [var.project]
    }
  }

  # StartInstanceRefresh with a new launch template version: ASG validates
  # that it may launch with it (RunInstances + PassRole for the profile).
  statement {
    sid       = "Launch"
    actions   = ["ec2:RunInstances", "ec2:CreateTags"]
    resources = ["*"]
  }

  statement {
    sid       = "PassInstanceRole"
    actions   = ["iam:PassRole"]
    resources = ["${local.arn}:iam::${local.account}:role/${var.project}-*-osticket"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }

  statement {
    sid       = "Notify"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.this.arn]
  }

  statement {
    sid       = "NotifyKey"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = [aws_kms_key.this.arn]
  }
}

resource "aws_iam_role_policy" "this" {
  name   = "ami-rollout"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.this.json
}

# -----------------------------------------------------------------------------
# Function
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/lambda/${var.name}-ami-rollout"
  retention_in_days = 90
}

resource "aws_lambda_function" "this" {
  function_name    = "${var.name}-ami-rollout"
  description      = "Gated osTicket AMI rollout: Image Builder -> dev/test -> prod"
  role             = aws_iam_role.this.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "rollout.handler"
  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256
  timeout          = 60
  memory_size      = 256

  # One rollout at a time: events for the same image never race each other.
  reserved_concurrent_executions = 1

  environment {
    variables = {
      PROJECT                 = var.project
      INITIAL_STAGES          = join(",", var.initial_stages)
      PROMOTIONS              = jsonencode(var.promotions)
      BAKE_TIME_SECONDS       = tostring(var.bake_time_seconds)
      INSTANCE_WARMUP_SECONDS = tostring(var.instance_warmup_seconds)
      TOPIC_ARN               = aws_sns_topic.this.arn
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.this.name
  }

  depends_on = [aws_iam_role_policy.this]
}

# -----------------------------------------------------------------------------
# Triggers
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_event_rule" "image_available" {
  name        = "${var.name}-ami-available"
  description = "New osTicket AMI built"
  event_pattern = jsonencode({
    source        = ["aws.imagebuilder"]
    "detail-type" = ["EC2 Image Builder Image State Change"]
    resources     = [{ prefix = "${local.arn}:imagebuilder:${local.region}:${local.account}:image/${lower(var.pipeline_name)}/" }]
    detail        = { state = { status = ["AVAILABLE"] } }
  })
}

resource "aws_cloudwatch_event_rule" "refresh_succeeded" {
  name        = "${var.name}-refresh-succeeded"
  description = "osTicket instance refresh succeeded in a promotion stage"
  event_pattern = jsonencode({
    source        = ["aws.autoscaling"]
    "detail-type" = ["EC2 Auto Scaling Instance Refresh Succeeded"]
    detail        = { AutoScalingGroupName = [for s in keys(var.promotions) : "${var.project}-${s}-osticket"] }
  })
}

resource "aws_cloudwatch_event_rule" "refresh_problem" {
  name        = "${var.name}-refresh-problem"
  description = "osTicket instance refresh failed, was cancelled or rolled back"
  event_pattern = jsonencode({
    source = ["aws.autoscaling"]
    "detail-type" = [
      "EC2 Auto Scaling Instance Refresh Failed",
      "EC2 Auto Scaling Instance Refresh Cancelled",
      "EC2 Auto Scaling Instance Refresh Rollback Started",
      "EC2 Auto Scaling Instance Refresh Rollback Failed",
    ]
    detail = { AutoScalingGroupName = [{ prefix = "${var.project}-" }] }
  })
}

resource "aws_cloudwatch_event_rule" "refresh_reverted" {
  name        = "${var.name}-refresh-reverted"
  description = "osTicket instance refresh failed, cancelled or rolled back (re-pin the launch template)"
  event_pattern = jsonencode({
    source = ["aws.autoscaling"]
    "detail-type" = [
      "EC2 Auto Scaling Instance Refresh Failed",
      "EC2 Auto Scaling Instance Refresh Cancelled",
      "EC2 Auto Scaling Instance Refresh Rollback Succeeded",
    ]
    detail = { AutoScalingGroupName = [{ prefix = "${var.project}-" }] }
  })
}

locals {
  lambda_rules = {
    image_available   = aws_cloudwatch_event_rule.image_available
    refresh_succeeded = aws_cloudwatch_event_rule.refresh_succeeded
    refresh_reverted  = aws_cloudwatch_event_rule.refresh_reverted
  }
}

resource "aws_cloudwatch_event_target" "lambda" {
  for_each = local.lambda_rules
  rule     = each.value.name
  arn      = aws_lambda_function.this.arn

  retry_policy {
    maximum_retry_attempts       = 4
    maximum_event_age_in_seconds = 3600
  }
}

resource "aws_lambda_permission" "events" {
  for_each      = local.lambda_rules
  statement_id  = "events-${each.key}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this.function_name
  principal     = "events.amazonaws.com"
  source_arn    = each.value.arn
}

resource "aws_cloudwatch_event_target" "problem" {
  rule = aws_cloudwatch_event_rule.refresh_problem.name
  arn  = aws_sns_topic.this.arn
}

# -----------------------------------------------------------------------------
# Notifications (rollout started/skipped, refresh failures/rollbacks)
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "key" {
  statement {
    sid       = "Account"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["${local.arn}:iam::${local.account}:root"]
    }
  }
  statement {
    sid       = "EventBridge"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "this" {
  description         = "${var.name} AMI rollout notifications"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.key.json
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name}-ami-rollout"
  target_key_id = aws_kms_key.this.key_id
}

resource "aws_sns_topic" "this" {
  name              = "${var.name}-ami-rollout"
  kms_master_key_id = aws_kms_key.this.arn
}

data "aws_iam_policy_document" "topic" {
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.this.arn]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.refresh_problem.arn]
    }
  }
}

resource "aws_sns_topic_policy" "this" {
  arn    = aws_sns_topic.this.arn
  policy = data.aws_iam_policy_document.topic.json
}

resource "aws_sns_topic_subscription" "email" {
  for_each  = toset(var.notification_emails)
  topic_arn = aws_sns_topic.this.arn
  protocol  = "email"
  endpoint  = each.value
}
