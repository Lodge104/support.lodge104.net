terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.72"
    }
  }
}

# The SES domain identity (and its DKIM/DMARC/SPF DNS records) for the
# domain is assumed to already exist in this account -- this module only
# provisions an IAM user scoped to send mail through it, plus the SMTP
# credentials osTicket's SMTP mail account uses to authenticate.
data "aws_caller_identity" "current" {}

locals {
  identity_arn = "arn:aws:ses:${var.region}:${data.aws_caller_identity.current.account_id}:identity/${var.domain}"
}

# A single-purpose machine user: a group would add nothing.
#tfsec:ignore:aws-iam-no-user-attached-policies
resource "aws_iam_user" "smtp" {
  name = var.name
  path = "/ses-smtp/"
}

data "aws_iam_policy_document" "send_email" {
  statement {
    effect = "Allow"
    # SMTP authentication only ever exercises ses:SendRawEmail; SendEmail is
    # intentionally omitted to keep this IAM user scoped to what osTicket's
    # SMTP account actually needs.
    actions = ["ses:SendRawEmail"]
    resources = concat([
      local.identity_arn,
      ], [
      # Email-address identities, in case one is ever verified on its own.
      for a in var.from_addresses : "arn:aws:ses:${var.region}:${data.aws_caller_identity.current.account_id}:identity/${a}"
      ], [
      "arn:aws:ses:${var.region}:${data.aws_caller_identity.current.account_id}:configuration-set/${var.configuration_set_name}",
    ])

    # Only From addresses osTicket sends as.
    condition {
      test     = "StringLike"
      variable = "ses:FromAddress"
      values   = var.from_addresses
    }
  }

  statement {
    effect    = "Allow"
    actions   = ["ses:ListIdentities"]
    resources = ["*"]
  }
}

resource "aws_iam_user_policy" "send_email" {
  name   = "${var.name}-send-email"
  user   = aws_iam_user.smtp.name
  policy = data.aws_iam_policy_document.send_email.json
}

resource "aws_iam_access_key" "smtp" {
  user = aws_iam_user.smtp.name
}

# Persisted like RDS's managed master password -- an IAM access key's secret
# is only ever shown once, so without this it only exists in Terraform state.
# osTicket stores the SMTP password in its own DB (email account settings);
# paste it from this secret when configuring the account.
# Accepted: the AWS-managed Secrets Manager key is enough here.
#tfsec:ignore:aws-ssm-secret-use-customer-key
resource "aws_secretsmanager_secret" "smtp_credentials" {
  name                    = var.secret_name
  description             = "SES SMTP credentials for the ${var.name} IAM user."
  recovery_window_in_days = var.secret_recovery_window_in_days
}

resource "aws_secretsmanager_secret_version" "smtp_credentials" {
  secret_id = aws_secretsmanager_secret.smtp_credentials.id
  secret_string = jsonencode({
    username          = aws_iam_access_key.smtp.id
    password          = aws_iam_access_key.smtp.ses_smtp_password_v4
    access_key_id     = aws_iam_access_key.smtp.id
    secret_access_key = aws_iam_access_key.smtp.secret
  })
}
