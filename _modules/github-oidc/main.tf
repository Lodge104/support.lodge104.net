terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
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
  issuer  = "token.actions.githubusercontent.com"
  bucket  = "${local.arn}:s3:::${var.state_bucket}"
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.issuer}"
  client_id_list = ["sts.amazonaws.com"]
}

# One role per environment. Every claim must match exactly: this repository
# (by immutable ID), the protected branch, the GitHub environment (which holds
# the reviewers) and the one reusable workflow that deploys.
data "aws_iam_policy_document" "assume" {
  for_each = var.environments

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    dynamic "condition" {
      for_each = {
        aud                 = "sts.amazonaws.com"
        sub                 = "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repository}@${var.github_repository_id}:environment:${each.key}"
        repository_id       = var.github_repository_id
        repository_owner_id = var.github_owner_id
        environment         = each.key
        ref                 = "refs/heads/${var.branch}"
        job_workflow_ref    = "${var.github_owner}/${var.github_repository}/${var.workflow_path}@refs/heads/${var.branch}"
      }
      content {
        test     = "StringEquals"
        variable = "${local.issuer}:${condition.key}"
        values   = [condition.value]
      }
    }
  }
}

resource "aws_iam_role" "deploy" {
  for_each             = var.environments
  name                 = "${var.project}-${each.key}-ami-deploy"
  description          = "GitHub Actions: deploy a new AMI to ${each.key}"
  assume_role_policy   = data.aws_iam_policy_document.assume[each.key].json
  max_session_duration = 10800 # the refresh plus bake time outlasts one hour
}

# Enough for `terragrunt apply -target=aws_launch_template.app` on the app
# stack and an instance refresh; nothing else in the environment is writable.
data "aws_iam_policy_document" "deploy" {
  for_each = var.environments

  statement {
    sid       = "StateBucket"
    actions   = ["s3:ListBucket", "s3:GetBucketVersioning"]
    resources = [local.bucket]
  }

  statement {
    sid     = "StateRead"
    actions = ["s3:GetObject"]
    resources = [
      for s in ["app", "vpc", "alb", "efs", "rds", "monitoring"] :
      "${local.bucket}/${each.key}/${local.region}/${s}/terraform.tfstate"
    ]
  }

  statement {
    sid     = "StateWrite"
    actions = ["s3:PutObject"]
    resources = [
      "${local.bucket}/${each.key}/${local.region}/app/terraform.tfstate",
      "${local.bucket}/${each.key}/${local.region}/app/terraform.tfstate.tflock",
    ]
  }

  statement {
    sid       = "StateLock"
    actions   = ["s3:GetObject", "s3:DeleteObject"]
    resources = ["${local.bucket}/${each.key}/${local.region}/app/terraform.tfstate.tflock"]
  }

  statement {
    sid = "Describe"
    actions = [
      "autoscaling:DescribeAutoScalingGroups",
      "autoscaling:DescribeInstanceRefreshes",
      "cloudwatch:DescribeAlarms",
      "ec2:DescribeImages",
      "ec2:DescribeLaunchTemplates",
      "ec2:DescribeLaunchTemplateVersions",
      "ec2:DescribeSecurityGroups",
      "ssm:DescribeParameters",
    ]
    resources = ["*"]
  }

  statement {
    sid     = "ReadParameters"
    actions = ["ssm:GetParameter", "ssm:GetParameters", "ssm:ListTagsForResource"]
    resources = [
      "${local.arn}:ssm:${local.region}:${local.account}:parameter${var.ami_ssm_parameter}",
      "${local.arn}:ssm:${local.region}:${local.account}:parameter/${var.project}/${each.key}/ami-id",
    ]
  }

  statement {
    sid       = "PinAmi"
    actions   = ["ssm:PutParameter"]
    resources = ["${local.arn}:ssm:${local.region}:${local.account}:parameter/${var.project}/${each.key}/ami-id"]
  }

  statement {
    sid     = "ReadAppResources"
    actions = ["iam:GetRole", "iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:GetInstanceProfile", "secretsmanager:DescribeSecret", "secretsmanager:GetResourcePolicy"]
    resources = [
      "${local.arn}:iam::${local.account}:role/${var.project}-${each.key}-osticket",
      "${local.arn}:iam::${local.account}:instance-profile/${var.project}-${each.key}-osticket",
      "${local.arn}:secretsmanager:${local.region}:${local.account}:secret:${var.project}-${each.key}-osticket-??????",
    ]
  }

  statement {
    sid       = "LaunchTemplate"
    actions   = ["ec2:CreateLaunchTemplateVersion", "ec2:ModifyLaunchTemplate"]
    resources = ["${local.arn}:ec2:${local.region}:${local.account}:launch-template/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/osticket:project"
      values   = [var.project]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/osticket:rollout-stage"
      values   = [each.key]
    }
  }

  statement {
    sid       = "Refresh"
    actions   = ["autoscaling:StartInstanceRefresh"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/osticket:project"
      values   = [var.project]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/osticket:rollout-stage"
      values   = [each.key]
    }
  }

  # StartInstanceRefresh checks that the caller could launch from the template.
  statement {
    sid       = "Launch"
    actions   = ["ec2:RunInstances"]
    resources = ["*"]
    condition {
      test     = "ArnLike"
      variable = "ec2:LaunchTemplate"
      values   = ["${local.arn}:ec2:${local.region}:${local.account}:launch-template/*"]
    }
  }

  statement {
    sid       = "TagAtLaunch"
    actions   = ["ec2:CreateTags"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["RunInstances"]
    }
  }

  statement {
    sid       = "PassInstanceRole"
    actions   = ["iam:PassRole"]
    resources = ["${local.arn}:iam::${local.account}:role/${var.project}-${each.key}-osticket"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  for_each = var.environments
  name     = "ami-deploy"
  role     = aws_iam_role.deploy[each.key].id
  policy   = data.aws_iam_policy_document.deploy[each.key].json
}
